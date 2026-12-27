//! The switcher: a window over the whole display with a panel in the middle. The settings draw a small
//! one with the same code.
use crate::icons::icon;
use crate::layout::{
    EDGE, LINE, Layout, Space, TileParts, UnsortedBox, icon_scales, line_height, title_height,
};
use crate::platform::{
    Connection, Mark, Options, OverlayUpdate, Row, Tile, UiCommand, monotonic_micros,
};
use crate::style::{FONT, MEDIUM, Palette, SEMIBOLD, tooltip_view};
use gpui::{
    AccessibleAction, AnyElement, Bounds, Context, Div, FocusHandle, Font, FontFeatures,
    FontWeight, KeyDownEvent, LineCap, Modifiers, MouseMoveEvent, PathBuilder, PathStyle, Pixels,
    Point, Render, Rgba, Role, Stateful, StrokeOptions, StyledText, TextRun, Window, canvas, div,
    point, prelude::*, px, rgb, size,
};
use std::cell::Cell;
use std::rc::Rc;
use std::sync::Arc;

fn shortcuts_inhibited() -> bool {
    gpui_platform_linux::wayland_shortcuts_inhibited()
}

pub struct Overlay {
    bridge: Connection,
    session: i64,
    focus: FocusHandle,
    palette: Palette,
    theme: String,
    metrics: bool,
    rows: Vec<Row>,
    state: OverlayUpdate,
    options: Options,
    pointer: Option<Point<Pixels>>,
    first: bool,
    last_highlight: i64,
    previous_paint: Rc<Cell<i64>>,
}

impl Overlay {
    pub fn set_appearance(&mut self, palette: Palette, theme: String, cx: &mut Context<Self>) {
        self.palette = palette;
        self.theme = theme;
        cx.notify();
    }

    pub fn new(
        mut state: OverlayUpdate,
        bridge: Connection,
        palette: Palette,
        theme: String,
        metrics: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Self {
        let session = state.session;
        let focus = cx.focus_handle();
        focus.focus(window, cx);
        cx.observe_window_activation(window, |me, window, _| {
            me.report_focus(window.is_window_active());
        })
        .detach();
        if window.is_window_active() {
            bridge.send(UiCommand::Focus {
                session,
                active: true,
            });
        }
        let rows = state.rows.take().unwrap_or_default();
        let options = state.options.take().unwrap_or_default();
        Self {
            bridge,
            session,
            focus,
            palette,
            theme,
            metrics,
            rows,
            state,
            options,
            pointer: None,
            first: true,
            last_highlight: 0,
            previous_paint: Rc::new(Cell::new(0)),
        }
    }

    /// Background activity, such as a changed window title in another row, sends equal states.
    /// Only a visible change draws a frame.
    pub fn update(&mut self, mut state: OverlayUpdate, cx: &mut Context<Self>) {
        let rows = state.rows.take().filter(|rows| *rows != self.rows);
        let options = state
            .options
            .take()
            .filter(|options| *options != self.options);
        if rows.is_none() && options.is_none() && state == self.state {
            return;
        }
        if let Some(rows) = rows {
            self.rows = rows;
        }
        if let Some(options) = options {
            self.options = options;
        }
        self.state = state;
        cx.notify();
    }

    fn report_focus(&self, active: bool) {
        self.bridge.send(UiCommand::Focus {
            session: self.session,
            active,
        });
    }

    fn key(&self, event: &KeyDownEvent) {
        let key = &event.keystroke;
        self.bridge.send(UiCommand::Key {
            session: self.session,
            key: key.key.clone(),
            mods: modifier_bits(key.modifiers),
            text: key.key_char.clone(),
            received: monotonic_micros(),
            inhibited: shortcuts_inhibited(),
        });
    }

    fn picture(&self, blurred: bool) -> Picture<'_> {
        Picture {
            rows: &self.rows,
            state: &self.state,
            options: &self.options,
            palette: self.palette,
            theme: &self.theme,
            blurred,
            bare: false,
            scale: 1.0,
        }
    }

    /// Lets the pointer and screen readers use a tile.
    fn live_tile(
        &self,
        element: Stateful<Div>,
        row: &Row,
        index: usize,
        cx: &Context<Self>,
    ) -> AnyElement {
        let tile = &row.items[index];
        let current = row.id == self.state.selected_row;
        let selected = current && self.state.selected_index == index as i32;
        let (session, bridge) = (self.session, self.bridge.clone());
        let (row_id, token) = (row.id.clone(), tile.token.clone());
        let pick = Rc::new(move |activate| {
            bridge.send(UiCommand::Pick {
                session,
                row: row_id.clone(),
                token: token.clone(),
                activate,
            });
        });
        let (click, accessible) = (pick.clone(), pick.clone());
        element
            .role(Role::ListBoxOption)
            .aria_label(describe(tile, &tile.note, ", "))
            .aria_selected(selected)
            .when(selected, |element| element.aria_active_descendant())
            .when_some(number_key(index, current), |element, number| {
                element.aria_keyshortcuts(number)
            })
            .tooltip(tooltip_view(
                describe(tile, &tile.detail, "\n"),
                self.palette,
            ))
            // The pointer may be there by chance when the switcher opens, or on another row.
            .when(current && !selected, |element| {
                element.on_mouse_move(cx.listener(move |me, event: &MouseMoveEvent, _, _| {
                    if me.pointer.is_some_and(|last| last != event.position) {
                        pick(false);
                    }
                }))
            })
            .on_any_mouse_down(|_, _, cx| cx.stop_propagation())
            .on_click(move |_, _, _| click(true))
            .on_a11y_action(AccessibleAction::Click, move |_, _, _| accessible(true))
            .into_any_element()
    }

    /// A click on the title of the box leads to the page where the user sorts these apps.
    fn live_box(&self, element: Stateful<Div>) -> AnyElement {
        let (session, bridge) = (self.session, self.bridge.clone());
        let sort = Rc::new(move || bridge.send(UiCommand::SortApps { session }));
        let (click, accessible) = (sort.clone(), sort);
        element
            .role(Role::Button)
            .aria_label(UNSORTED)
            .tooltip(tooltip_view(
                "Open, but in no collection. Click to sort them.".to_owned(),
                self.palette,
            ))
            .on_any_mouse_down(|_, _, cx| cx.stop_propagation())
            .on_click(move |_, _, _| click())
            .on_a11y_action(AccessibleAction::Click, move |_, _, _| accessible())
            .into_any_element()
    }

    /// Lets the pointer and screen readers use the title of another row.
    fn live_title(&self, element: Stateful<Div>, row: &Row) -> AnyElement {
        if row.id == self.state.selected_row {
            return element.into_any_element();
        }
        let (session, bridge) = (self.session, self.bridge.clone());
        let id = row.id.clone();
        element
            .role(Role::Button)
            .aria_label(row.label.clone())
            .on_any_mouse_down(|_, _, cx| cx.stop_propagation())
            .on_click(move |_, _, _| {
                bridge.send(UiCommand::ChooseRow {
                    session,
                    row: id.clone(),
                })
            })
            .into_any_element()
    }
}

impl Render for Overlay {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let session = self.session;

        if self.metrics && self.first {
            let screen = self.state.screen.clone();
            window.on_next_frame(move |window, _| {
                let viewport = window.viewport_size();
                eprintln!(
                    "gpui first_frame_us {} output {} dpr {} size {} {}",
                    monotonic_micros() - session,
                    screen,
                    window.scale_factor(),
                    f32::from(viewport.width),
                    f32::from(viewport.height)
                );
            });
        }
        self.first = false;

        if self.metrics && self.state.highlight_at > self.last_highlight {
            let highlight = self.state.highlight_at;
            let previous = self.previous_paint.clone();
            self.last_highlight = highlight;
            // The frame update presents before GPUI drains deferred effects.
            // Registering another frame callback here would add a refresh interval.
            cx.defer(move |_| {
                let now = monotonic_micros();
                let last = previous.replace(now);
                eprintln!("gpui highlight_us {}", now - highlight);
                if last > 0 {
                    eprintln!("gpui frame_gap_us {}", now - last);
                }
            });
        }
        let geometry = self
            .picture(false)
            .geometry(|text, size, weight| text_width(window, text, size, weight));
        let viewport = window.viewport_size();
        let edge = |space: Pixels, length: f32| ((space - px(length)) / 2.0).floor();
        let place = Bounds {
            origin: point(
                edge(viewport.width, geometry.width),
                edge(viewport.height, geometry.height),
            ),
            size: size(px(geometry.width), px(geometry.height)),
        };
        let blurred = gpui_platform_linux::wayland_set_blur_area(place, px(CORNER));
        let panel = self
            .picture(blurred)
            .panel(
                &geometry,
                |element, row, index| self.live_tile(element, row, index, cx),
                |element, row| self.live_title(element, row),
                |element| self.live_box(element),
            )
            .absolute()
            .left(place.origin.x)
            .top(place.origin.y)
            .role(Role::ListBox)
            .aria_label("Desktop Collections switcher");
        div()
            .id("switcher")
            .size_full()
            .relative()
            .font_family(FONT)
            .track_focus(&self.focus)
            .on_key_down(cx.listener(|me, event: &KeyDownEvent, _, cx| {
                me.key(event);
                cx.stop_propagation();
            }))
            .on_modifiers_changed(
                cx.listener(|me, event: &gpui::ModifiersChangedEvent, _, _| {
                    me.bridge.send(UiCommand::Modifiers {
                        session: me.session,
                        mods: modifier_bits(event.modifiers),
                    });
                }),
            )
            .on_mouse_move(cx.listener(|me, event: &MouseMoveEvent, _, _| {
                me.pointer = Some(event.position);
            }))
            .on_any_mouse_down(cx.listener(|me, _, _, _| {
                me.bridge.send(UiCommand::Cancel {
                    session: me.session,
                });
            }))
            .on_scroll(cx.listener(|me, event: &gpui::ScrollEvent, _, _| {
                let delta = event.delta.pixel_delta(px(30.0));
                let x = f32::from(delta.x);
                let y = f32::from(delta.y);
                let dominant = if x.abs() > y.abs() { x } else { y };
                me.bridge.send(UiCommand::Wheel {
                    session: me.session,
                    delta: (dominant * 4.0).round() as i32,
                });
            }))
            .child(panel)
    }
}

/// The name of an app, the title of its window if that says more, and something about it.
fn describe(tile: &Tile, about: &str, separator: &str) -> String {
    let title = if tile.title == tile.name {
        ""
    } else {
        &tile.title
    };
    let mut texts = vec![tile.name.as_str(), title, about];
    texts.retain(|text| !text.is_empty());
    texts.join(separator)
}

/// The number that selects an app of the current row.
fn number_key(index: usize, current: bool) -> Option<String> {
    (index < 10 && current).then(|| ((index + 1) % 10).to_string())
}

pub fn modifier_bits(mods: Modifiers) -> u8 {
    u8::from(mods.shift)
        | u8::from(mods.control) << 1
        | u8::from(mods.alt) << 2
        | u8::from(mods.platform) << 3
}

/// How wide a text is in one line.
pub fn text_width(window: &Window, text: &str, size: f32, weight: FontWeight) -> f32 {
    let run = text_run(text.len(), weight, rgb(0));
    let text_system = window.text_system();
    let line = text_system.shape_line(text.to_owned().into(), px(size), &[run], None);
    line.width().into()
}

pub fn text_run(len: usize, weight: FontWeight, color: Rgba) -> TextRun {
    TextRun {
        len,
        font: Font {
            family: FONT.into(),
            weight,
            ..Font::default()
        },
        color: color.into(),
        background_color: None,
        underline: None,
        strikethrough: None,
    }
}

/// Radius of the corners of the panel and of a tile, and how far a selected tile stays away from its
/// neighbors.
const CORNER: f32 = 14.0;
const TILE_CORNER: f32 = 12.0;
const TILE_INSET: f32 = 3.0;
/// How visible the rows are that are not selected.
const DIMMED: f32 = 0.36;
/// The name of the box with the running apps that have no place, and of the bubble in the settings.
pub const UNSORTED: &str = "Not sorted yet";
/// The border of the box is this far above and below its content, so that nothing touches it.
const BOX_EDGE: f32 = 4.0;
/// How large its title is compared to the one of the row.
const BOX_TITLE: f32 = 0.8;
/// How far letters stand below the upper edge of their line, for a font size of 1.
const BASELINE: f32 = 0.96;
/// Space for a message or the title of a window.
const LAST_LINE: f32 = 22.0;

/// What the switcher looks like.
pub struct Picture<'a> {
    pub rows: &'a [Row],
    /// What is selected, and the size of the display.
    pub state: &'a OverlayUpdate,
    pub options: &'a Options,
    pub palette: Palette,
    pub theme: &'a str,
    /// Whether the desktop behind the panel is blurred.
    pub blurred: bool,
    /// Without a background of its own, for a place that has one.
    pub bare: bool,
    /// 1 is the size on the display.
    pub scale: f32,
}

/// The size of the switcher and the places of its parts before it is scaled.
pub struct Geometry {
    layout: Layout,
    tiles: Vec<Vec<TileShape>>,
    pub width: f32,
    pub height: f32,
}

struct TileShape {
    parts: TileParts,
    /// Where the second line of the note starts, if it has one.
    second_line: Option<usize>,
}

impl Geometry {
    /// Size of an icon of the selected collection if it is this much larger than a usual one.
    pub fn icon_of_size(&self, scale: f32) -> f32 {
        self.layout.current.parts(scale, 1).icon
    }
}

/// Where a note continues on a second line because it is too long for one.
fn second_line(text: &str, size: f32, width: f32, measure: impl Fn(&str) -> f32) -> Option<usize> {
    // Letters are not wider than high, so most notes need no measuring.
    if text.chars().count() as f32 * size <= width || measure(text) <= width {
        return None;
    }
    let spaces = text.match_indices(' ').map(|(place, _)| place);
    let fitting = spaces.take_while(|&place| measure(&text[..place]) <= width);
    fitting.last().map(|place| place + 1)
}

fn note_weight(tile: &Tile) -> FontWeight {
    if tile.mark == Mark::Red {
        SEMIBOLD
    } else {
        MEDIUM
    }
}

/// The title of a row. Its parts have different colors.
struct Title {
    text: String,
    /// Where the desktops and the search text start.
    desktops: usize,
    search: usize,
}

impl Picture<'_> {
    /// `measure` tells how wide a text is with a font size and weight.
    pub fn geometry(&self, measure: impl Fn(&str, f32, FontWeight) -> f32) -> Geometry {
        let apps: Vec<usize> = self.rows.iter().map(Row::own).collect();
        let current = self.rows.iter().position(|row| self.is_current(row));
        let unsorted = current.map_or(0, |row| self.rows[row].unsorted);
        let last_line = if self.last_line().is_some() {
            LAST_LINE
        } else {
            0.0
        };
        let height = self.state.height - last_line;
        let space = Space::new(self.state.width, height, self.options);
        let layout = Layout::new(&space, &apps, unsorted, current, |row, style| {
            let row = &self.rows[row];
            let title = self.title_text(row);
            measure(&title.text, style.title, self.title_weight(row))
        });
        let shapes = |(number, row): (usize, &Row)| {
            let style = layout.style(number);
            let shape = |(tile, scale): (&Tile, f32)| {
                let measure = |text: &str| measure(text, style.note, note_weight(tile));
                let second_line = second_line(&tile.note, style.note, style.label, measure);
                let lines = usize::from(!tile.note.is_empty()) + usize::from(second_line.is_some());
                TileShape {
                    parts: style.parts(scale, lines),
                    second_line,
                }
            };
            let scales = icon_scales(row, self.options);
            row.items.iter().zip(scales).map(shape).collect()
        };
        Geometry {
            width: layout.width.round(),
            height: (layout.height + last_line).round(),
            tiles: self.rows.iter().enumerate().map(shapes).collect(),
            layout,
        }
    }

    /// Draws everything. The others add what the pointer can do with a tile, the title of a row and the
    /// title of the box.
    pub fn panel(
        &self,
        geometry: &Geometry,
        live_tile: impl Fn(Stateful<Div>, &Row, usize) -> AnyElement,
        live_title: impl Fn(Stateful<Div>, &Row) -> AnyElement,
        live_box: impl Fn(Stateful<Div>) -> AnyElement,
    ) -> Stateful<Div> {
        let p = if self.bare {
            self.palette
        } else {
            self.palette.on_panel()
        };
        let layout = &geometry.layout;
        let selected = self.state.selected_index.max(0) as usize;
        let current = self.rows.iter().position(|row| self.is_current(row));
        let hidden = current
            .filter(|&row| selected < self.rows[row].items.len())
            .map_or(0.0, |row| layout.scroll(row, selected));
        let mut parts: Vec<AnyElement> = Vec::new();
        if let Some(unsorted) = &layout.unsorted {
            let title = self.box_title(unsorted, layout.current.title, hidden, p);
            parts.push(self.unsorted_box(unsorted, hidden, p));
            parts.push(live_box(title.id("switcher-unsorted")));
        }
        for (number, row) in self.rows.iter().enumerate() {
            if row.own() == 0 {
                parts.push(self.empty(number, row, geometry, hidden, p));
            }
            for index in 0..row.items.len() {
                let (left, top) = layout.tile(number, index);
                let tile = self
                    .tile(row, (number, index), geometry, p)
                    .id(("switcher-item", number * 1000 + index))
                    .absolute()
                    .left(self.length(left))
                    .top(self.length(top - hidden));
                parts.push(live_tile(tile, row, index));
            }
        }
        for (number, row) in self.rows.iter().enumerate() {
            let size = layout.style(number).title;
            // The title is in the middle of the panel, unless something is beside its apps. Text needs a
            // bit more space if it is drawn small.
            let is_beside = layout.unsorted.is_some_and(|unsorted| unsorted.is_beside);
            let (left, width) = if is_beside && self.is_current(row) {
                let icons = layout.icons(number);
                (icons.left - 4.0, icons.width + 8.0)
            } else {
                (CORNER, geometry.width - 2.0 * CORNER)
            };
            let title = self
                .title(row, size, p)
                .id(("switcher-title", number))
                .absolute()
                .left(self.length(left))
                .w(self.length(width))
                .top(self.length(layout.title_top(number) - hidden))
                .h(self.length(title_height(size)));
            parts.push(live_title(title, row));
        }
        let lines = self.connections(layout, hidden);
        div()
            .id("switcher-panel")
            .w(self.length(geometry.width))
            .h(self.length(geometry.height))
            .overflow_hidden()
            .text_color(p.label)
            .when(!self.bare, |element| {
                let edge = div()
                    .absolute()
                    .inset_0()
                    .rounded(self.length(CORNER))
                    .border_1()
                    .border_color(p.ink(if p.dark { 0.14 } else { 0.08 }));
                element
                    .rounded(self.length(CORNER))
                    .bg(self.palette.panel(self.blurred))
                    .child(edge)
            })
            .when(!lines.is_empty(), |element| {
                element.child(draw_lines(lines, p, self.scale))
            })
            .children(parts)
            .when_some(self.last_line().map(str::to_owned), |element, line| {
                element.child(
                    div()
                        .absolute()
                        .left(self.length(EDGE))
                        .right(self.length(EDGE))
                        .top(self.length(layout.height - EDGE + 5.0))
                        .truncate()
                        .text_center()
                        .text_color(p.secondary)
                        .text_size(self.length(11.0))
                        .line_height(self.length(line_height(11.0)))
                        .child(line),
                )
            })
    }

    fn length(&self, value: f32) -> Pixels {
        px(value * self.scale)
    }

    fn is_current(&self, row: &Row) -> bool {
        row.id == self.state.selected_row
    }

    /// A message, or the title of the selected window if the switcher shows them one by one. The line
    /// stays there without a title, so that the panel keeps its size.
    fn last_line(&self) -> Option<&str> {
        if !self.state.notice.is_empty() {
            return Some(&self.state.notice);
        }
        let row = self.rows.iter().find(|row| self.is_current(row));
        let tile = row.and_then(|row| row.items.get(self.state.selected_index.max(0) as usize));
        let title = tile.map_or("", |tile| tile.title.as_str());
        self.options.group_windows.then_some(title)
    }

    fn title_text(&self, row: &Row) -> Title {
        let mut text = row.label.clone();
        if !row.quick {
            text.push_str(&format!(" – {}", row.number));
        }
        let desktops = text.len();
        if !row.quick && !row.desktops.is_empty() {
            text.push_str(&format!(" – {}", row.desktops));
        }
        let search = text.len();
        if self.is_current(row) && !self.state.query.is_empty() {
            text.push_str(&format!("  Search: {}", self.state.query));
        }
        Title {
            text,
            desktops,
            search,
        }
    }

    fn title_weight(&self, row: &Row) -> FontWeight {
        if self.is_current(row) {
            SEMIBOLD
        } else {
            MEDIUM
        }
    }

    fn title(&self, row: &Row, size: f32, p: Palette) -> Div {
        let title = self.title_text(row);
        let weight = self.title_weight(row);
        let parts = [
            (title.desktops, p.label),
            (title.search - title.desktops, p.secondary),
            (title.text.len() - title.search, p.accent),
        ];
        let runs = parts.into_iter().filter(|(length, _)| *length > 0);
        let runs = runs.map(|(length, color)| text_run(length, weight, color));
        let text = StyledText::new(title.text).with_runs(runs.collect());
        div()
            .truncate()
            .text_center()
            .text_size(self.length(size))
            .line_height(self.length(LINE * size))
            .when(!self.is_current(row), |element| element.opacity(DIMMED))
            .child(text)
    }

    /// The box around the apps without a place.
    fn unsorted_box(&self, place: &UnsortedBox, hidden: f32, p: Palette) -> AnyElement {
        div()
            .absolute()
            .left(self.length(place.left))
            .top(self.length(place.top - BOX_EDGE - hidden))
            .w(self.length(place.width))
            .h(self.length(place.height + 2.0 * BOX_EDGE))
            .rounded(self.length(CORNER))
            .border_1()
            .border_color(p.ink(0.1))
            .bg(p.ink(0.05))
            .into_any_element()
    }

    /// Its title, on the same line as the one of the row.
    fn box_title(&self, place: &UnsortedBox, title: f32, hidden: f32, p: Palette) -> Div {
        let size = title * BOX_TITLE;
        let parts = [(UNSORTED, p.secondary), (" ›", p.tertiary)];
        let runs = parts.map(|(text, color)| text_run(text.len(), MEDIUM, color));
        let text = StyledText::new(parts.map(|(text, _)| text).concat()).with_runs(runs.to_vec());
        let lower = (title - size) * BASELINE;
        div()
            .absolute()
            .left(self.length(place.left))
            .top(self.length(place.top + lower - hidden))
            .w(self.length(place.width))
            .h(self.length(title_height(title) - lower))
            .truncate()
            .text_center()
            .text_size(self.length(size))
            .line_height(self.length(LINE * size))
            .child(text)
    }

    /// The words in a row without apps.
    fn empty(
        &self,
        number: usize,
        row: &Row,
        geometry: &Geometry,
        hidden: f32,
        p: Palette,
    ) -> AnyElement {
        let layout = &geometry.layout;
        let height = layout.style(number).tile.1;
        let current = self.is_current(row);
        let space = layout.icons(number);
        div()
            .absolute()
            .left(self.length(space.left))
            .w(self.length(space.width))
            .top(self.length(space.top - hidden))
            .h(self.length(height))
            .line_height(self.length(height))
            .text_center()
            .text_size(self.length(11.0))
            .text_color(p.tertiary)
            .when(!current, |element| element.opacity(DIMMED))
            .child(if current && !self.state.query.is_empty() {
                "No matching apps"
            } else {
                "No apps"
            })
            .into_any_element()
    }

    /// A tile without its place.
    fn tile(
        &self,
        row: &Row,
        (number, index): (usize, usize),
        geometry: &Geometry,
        p: Palette,
    ) -> Div {
        let tile = &row.items[index];
        let current = self.is_current(row);
        let selected = current && self.state.selected_index == index as i32;
        let style = geometry.layout.style(number);
        let TileShape { parts, second_line } = &geometry.tiles[number][index];
        let (width, height) = style.tile;
        let text = |top: f32, size: f32| {
            div()
                .absolute()
                .left(self.length(parts.label.0))
                .top(self.length(top))
                .w(self.length(parts.label.1))
                .h(self.length(line_height(size)))
                .truncate()
                .text_center()
                .text_size(self.length(size))
                .line_height(self.length(LINE * size))
        };
        let note_color = match tile.mark {
            Mark::None => p.secondary,
            Mark::Red => p.red_text,
            Mark::Green => p.green_text,
            Mark::Blue => p.blue,
        };
        let note = |line: usize, content: &str| {
            text(parts.note_top + line as f32 * LINE * style.note, style.note)
                .font_weight(note_weight(tile))
                .text_color(note_color)
                .child(content.to_owned())
        };
        let (first, second) = match second_line {
            Some(start) => (tile.note[..*start].trim_end(), Some(&tile.note[*start..])),
            None => (tile.note.as_str(), None),
        };
        // The color of the mark: how strong its area and its border are, and how wide that is.
        let mark = match (tile.mark, selected) {
            (Mark::None, _) => None,
            (Mark::Red, false) => Some((p.red, 0.18, 0.78, 1.5)),
            (Mark::Red, true) => Some((p.red, 0.28, 0.78, 1.5)),
            (Mark::Green, false) => Some((p.green, 0.1, 0.55, 1.0)),
            (Mark::Green, true) => Some((p.green, 0.16, 0.55, 1.0)),
            (Mark::Blue, false) => Some((p.blue, 0.16, 0.82, 1.0)),
            (Mark::Blue, true) => Some((p.blue, 0.24, 0.82, 1.0)),
        };
        let frame = || {
            div()
                .absolute()
                .inset(self.length(TILE_INSET))
                .rounded(self.length(TILE_CORNER))
        };
        let open = tile.running || tile.mark == Mark::Blue;
        let icon = icon(
            self.theme,
            &tile.icon,
            &tile.name,
            parts.icon * self.scale,
            if open { 1.0 } else { 0.55 },
            p,
        );
        div()
            .w(self.length(width))
            .h(self.length(height))
            .opacity(strength(row, tile, current))
            .when(selected, |element| {
                let strength = if tile.mark == Mark::Red { 0.18 } else { 0.22 };
                element.child(frame().bg(p.accent.alpha(strength)))
            })
            .when_some(mark, |element, (color, area, border, width)| {
                element.child(
                    frame()
                        .bg(color.alpha(area))
                        .border(self.length(width))
                        .border_color(color.alpha(border)),
                )
            })
            .child(
                div()
                    .absolute()
                    .left(self.length(((width - parts.icon) / 2.0).floor()))
                    .top(self.length(parts.icon_top))
                    .child(icon),
            )
            .child(
                text(parts.name_top, style.name)
                    .font_weight(MEDIUM)
                    .child(tile.name.clone()),
            )
            .child(note(0, first))
            .children(second.map(|second| note(1, second)))
            .when_some(number_key(index, current), |element, number| {
                let size = (style.note - 0.5).max(8.0);
                element.child(
                    div()
                        .absolute()
                        .top(self.length(4.0))
                        .right(self.length(8.0))
                        .w(self.length(18.0))
                        .text_right()
                        .text_size(self.length(size))
                        .line_height(self.length(LINE * size))
                        .font_weight(SEMIBOLD)
                        .font_features(FontFeatures(Arc::new(vec![("tnum".to_owned(), 1)])))
                        .text_color(p.ink(if selected { 0.98 } else { 0.85 }))
                        .child(number),
                )
            })
    }

    /// Lines from apps of Quick Access to the same apps in the collection. Only apps with a window of
    /// their own in every collection have one.
    fn connections(&self, layout: &Layout, hidden: f32) -> Vec<Line> {
        let quick = self.rows.iter().position(|row| row.quick);
        let quick = quick.filter(|_| self.options.connect_duplicates);
        let is_quick = |row: &Row| self.is_current(row) && row.quick;
        // With Quick Access selected, there is only the collection that one came from.
        let from_quick = self.rows.iter().any(is_quick);
        let home = self
            .rows
            .iter()
            .position(|row| !row.quick && (from_quick || self.is_current(row)));
        let (Some(quick), Some(home)) = (quick, home) else {
            return Vec::new();
        };
        let place = |row: usize, index: usize, bottom: bool| {
            let (left, top) = layout.tile(row, index);
            let (width, height) = layout.style(row).tile;
            let edge = if bottom { height } else { 0.0 };
            (left + width / 2.0, top + edge - hidden)
        };
        let apps = self.rows[quick].items.iter().enumerate();
        apps.filter(|(_, tile)| tile.per_collection)
            .flat_map(|(index, tile)| {
                let others = self.rows[home].items.iter().enumerate();
                let same = others.filter(|(_, other)| other.app == tile.app);
                same.map(move |(other, _)| (index, other))
            })
            .map(|(index, other)| {
                let above = quick < home;
                Line {
                    from: place(quick, index, above),
                    to: place(home, other, !above),
                }
            })
            .collect()
    }
}

/// Everything except for the current row steps back.
fn strength(row: &Row, tile: &Tile, current: bool) -> f32 {
    match (row.quick, tile.mark) {
        (true, Mark::Blue) => 1.0,
        (true, _) if tile.running => 0.76,
        (true, _) => 0.48,
        (false, _) if current => 1.0,
        (false, _) => DIMMED,
    }
}

#[derive(Debug, PartialEq)]
struct Line {
    from: (f32, f32),
    to: (f32, f32),
}

fn draw_lines(lines: Vec<Line>, p: Palette, scale: f32) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            let place = |x: f32, y: f32| {
                let origin = bounds.origin;
                point(origin.x + px(x * scale), origin.y + px(y * scale))
            };
            let mut curves = PathBuilder::default().with_style(PathStyle::Stroke(StrokeOptions {
                line_width: 2.5 * scale,
                line_cap: LineCap::Round,
                ..StrokeOptions::default()
            }));
            for Line { from, to } in &lines {
                let bend = (to.1 - from.1) * 0.42;
                curves.move_to(place(from.0, from.1));
                curves.cubic_bezier_to(
                    place(to.0, to.1),
                    place(from.0, from.1 + bend),
                    place(to.0, to.1 - bend),
                );
            }
            if let Ok(curves) = curves.build() {
                window.paint_path(curves, p.blue.alpha(0.6));
            }
        },
    )
    .absolute()
    .inset_0()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tile(app: &str, mark: Mark, running: bool) -> Tile {
        Tile {
            app: app.to_owned(),
            name: app.to_owned(),
            mark,
            running,
            per_collection: app == "web",
            ..Tile::default()
        }
    }

    fn rows() -> Vec<Row> {
        let row = |id: &str, number: usize, items: Vec<Tile>| Row {
            id: id.to_owned(),
            label: id.to_owned(),
            number,
            desktops: "D1 D4".to_owned(),
            quick: number == 0,
            items,
            unsorted: 0,
        };
        vec![
            row(
                "@quick",
                0,
                vec![
                    tile("mail", Mark::Blue, true),
                    tile("web", Mark::None, true),
                ],
            ),
            row("Study", 3, vec![tile("web", Mark::None, false)]),
            row(
                "Work",
                1,
                vec![
                    tile("editor", Mark::Red, true),
                    tile("web", Mark::None, true),
                ],
            ),
        ]
    }

    fn state(row: &str) -> OverlayUpdate {
        OverlayUpdate {
            selected_row: row.to_owned(),
            width: 1512.0,
            height: 944.0,
            ..OverlayUpdate::default()
        }
    }

    fn check<T>(
        rows: &[Row],
        state: &OverlayUpdate,
        options: &Options,
        look: impl Fn(&Picture, &Geometry) -> T,
    ) -> T {
        let picture = Picture {
            rows,
            state,
            options,
            palette: Palette::new(true),
            theme: "",
            blurred: false,
            bare: false,
            scale: 1.0,
        };
        // About as wide as with a real font.
        let measure = |text: &str, size: f32, _| text.chars().count() as f32 * size * 0.6;
        look(&picture, &picture.geometry(measure))
    }

    #[test]
    fn titles_name_the_collection_its_desktops_and_the_search() {
        let title = |state: &OverlayUpdate, row: usize| {
            check(&rows(), state, &Options::default(), |picture, _| {
                let title = picture.title_text(&picture.rows[row]);
                let (name, rest) = title.text.split_at(title.desktops);
                let (desktops, search) = rest.split_at(title.search - title.desktops);
                [name, desktops, search].map(str::to_owned)
            })
        };
        let mut state = state("Work");
        assert_eq!(title(&state, 2), ["Work – 1", " – D1 D4", ""]);
        assert_eq!(title(&state, 0), ["@quick", "", ""]);
        state.query = "fi".to_owned();
        assert_eq!(title(&state, 2), ["Work – 1", " – D1 D4", "  Search: fi"]);
        assert_eq!(title(&state, 1), ["Study – 3", " – D1 D4", ""]);
    }

    #[test]
    fn only_messages_and_window_titles_need_a_line_below_the_rows() {
        let mut rows = rows();
        rows[2].items[0].title = "Notes.md".to_owned();
        let mut state = state("Work");
        let mut options = Options::default();
        let look = |state: &OverlayUpdate, options: &Options| {
            check(&rows, state, options, |picture, geometry| {
                (picture.last_line().map(str::to_owned), geometry.height)
            })
        };
        let (line, height) = look(&state, &options);
        assert_eq!(line, None);
        options.group_windows = true;
        let title = Some("Notes.md".to_owned());
        assert_eq!(look(&state, &options), (title, height + LAST_LINE));
        // The panel keeps its size while the selection moves.
        state.selected_index = 1;
        assert_eq!(
            look(&state, &options),
            (Some(String::new()), height + LAST_LINE)
        );
        state.notice = "Saved.".to_owned();
        assert_eq!(look(&state, &options).0.as_deref(), Some("Saved."));
    }

    #[test]
    fn lines_lead_from_quick_access_to_the_selected_collection() {
        let options = Options {
            connect_duplicates: true,
            ..Options::default()
        };
        let lines = |rows: &[Row], row: &str, options: &Options| {
            check(rows, &state(row), options, |picture, geometry| {
                let layout = &geometry.layout;
                let middle = |row: usize, index: usize, bottom: bool| {
                    let (left, top) = layout.tile(row, index);
                    let (width, height) = layout.style(row).tile;
                    (left + width / 2.0, if bottom { top + height } else { top })
                };
                let expected = Line {
                    from: middle(0, 1, true),
                    to: middle(rows.len() - 1, 1, false),
                };
                let lines = picture.connections(layout, 0.0);
                assert!(lines.iter().all(|line| *line == expected));
                lines.len()
            })
        };
        assert_eq!(lines(&rows(), "Work", &options), 1);
        assert_eq!(lines(&rows(), "Work", &Options::default()), 0);
        // Quick Access is selected. The collection that one came from is still there.
        let mut both = rows();
        both.remove(1);
        assert_eq!(lines(&both, "@quick", &options), 1);
        both.remove(0);
        assert_eq!(lines(&both, "Work", &options), 0);
    }

    #[test]
    fn long_notes_continue_on_a_second_line() {
        // 10 letters fit.
        fn lines(text: &str) -> Option<(&str, &str)> {
            let start = second_line(text, 12.0, 100.0, |text| text.len() as f32 * 10.0);
            start.map(|start| text.split_at(start))
        }
        assert_eq!(lines("M1 D2"), None);
        assert_eq!(lines("In Travels"), None);
        assert_eq!(lines("Switch to Study"), Some(("Switch to ", "Study")));
        assert_eq!(
            lines("In Study, International Projects"),
            Some(("In Study, ", "International Projects"))
        );
        // Only at a space, so the start of a very long name is enough.
        assert_eq!(lines("Internationalization"), None);

        // A note with two lines leaves less room for a large icon.
        let mut rows = rows();
        rows[2].items[0].uses = 90;
        let options = Options {
            adaptive: true,
            usage_range: [0.7, 1.3],
            ..Options::default()
        };
        let icon = |rows: &[Row]| {
            check(rows, &state("Work"), &options, |_, geometry| {
                (geometry.tiles[2][0].parts.icon, geometry.height)
            })
        };
        rows[2].items[0].note = "In Study".to_owned();
        let (one, height) = icon(&rows);
        rows[2].items[0].note = "In Study, International Projects".to_owned();
        let (two, same) = icon(&rows);
        assert!(one > two && two > 64.0, "{one} {two}");
        assert_eq!(height, same);
    }

    #[test]
    fn rows_that_are_not_selected_step_back() {
        let rows = rows();
        let strength = |row: usize, index: usize, current| {
            strength(&rows[row], &rows[row].items[index], current)
        };
        assert_eq!([strength(0, 0, false), strength(0, 1, false)], [1.0, 0.76]);
        assert_eq!([strength(1, 0, false), strength(1, 0, true)], [DIMMED, 1.0]);
    }
}
