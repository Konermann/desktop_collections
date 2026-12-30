//! The switcher: a window over the whole display with a panel in the middle. The settings draw a small
//! one with the same code.
use crate::icons::{icon, sharp_icon};
use crate::layout::{LINE, Layout, RowStyle, Space, TileParts, icon_scales};
use crate::platform::{
    Connection, Mark, Options, OverlayUpdate, Row, RowKind, Tile, UiCommand, monotonic_micros,
};
use crate::style::{FONT, MEDIUM, Palette, SEMIBOLD, tooltip_view};
use gpui::{
    AccessibleAction, AnyElement, Bounds, Context, Div, FocusHandle, Font, FontFeatures,
    FontWeight, KeyDownEvent, LineCap, Modifiers, MouseMoveEvent, PathBuilder, PathStyle, Pixels,
    Point, Render, Rgba, Role, Stateful, StrokeOptions, TextRun, Window, canvas, div, point,
    prelude::*, px, rgb, size,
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
            room: None,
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

    /// Lets the pointer and screen readers use the title of another row, and the one that leads to the
    /// page where the user sorts apps.
    fn live_title(&self, element: Stateful<Div>, row: &Row) -> AnyElement {
        let (session, bridge) = (self.session, self.bridge.clone());
        if self.picture(false).leads_to_settings(row) {
            let sort = Rc::new(move || bridge.send(UiCommand::SortApps { session }));
            let (click, accessible) = (sort.clone(), sort);
            return element
                .role(Role::Button)
                .aria_label(row.label.clone())
                .tooltip(tooltip_view(
                    "Open, but in no collection. Click to sort them.".to_owned(),
                    self.palette,
                ))
                .on_any_mouse_down(|_, _, cx| cx.stop_propagation())
                .on_click(move |_, _, _| click())
                .on_a11y_action(AccessibleAction::Click, move |_, _, _| accessible())
                .into_any_element();
        }
        if row.id == self.state.selected_row {
            return element.into_any_element();
        }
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

/// Radius of the corners of the panel.
const CORNER: f32 = 14.0;
/// Space for a message or the title of a window, and the size of its font.
const LAST_LINE: f32 = 22.0;
const LAST_LINE_FONT: f32 = 11.0;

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
    /// The space for the small one in the settings, which has no background of its own.
    pub room: Option<(f32, f32)>,
}

/// The size of the switcher and the places of its parts.
pub struct Geometry {
    layout: Layout,
    tiles: Vec<Vec<TileShape>>,
    pub width: f32,
    pub height: f32,
}

struct TileShape {
    parts: TileParts,
    /// Font size.
    name: f32,
    /// Where the second line of the note starts, if it has one.
    second_line: Option<usize>,
}

impl Geometry {
    /// Size of an icon of the selected collection if it is this much larger than a usual one.
    pub fn icon_of_size(&self, scale: f32) -> f32 {
        self.layout.current.parts(scale, 1).icon
    }
}

/// Letters are not wider than high, so short texts need no measuring.
fn fits(text: &str, size: f32, width: f32, measure: impl Fn() -> f32) -> bool {
    text.chars().count() as f32 * size <= width || measure() <= width
}

/// A long name gets a little smaller before it is cut. This is the smallest size, as a part of the usual one.
const SMALLEST_NAME: f32 = 0.84;

fn name_size(name: &str, usual: f32, width: f32, measure: impl Fn(f32) -> f32) -> f32 {
    let mut size = usual;
    while size - 0.5 >= usual * SMALLEST_NAME && !fits(name, size, width, || measure(size)) {
        size -= 0.5;
    }
    size
}

/// Where a note continues on a second line because it is too long for one.
fn second_line(text: &str, size: f32, width: f32, measure: impl Fn(&str) -> f32) -> Option<usize> {
    if fits(text, size, width, || measure(text)) {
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

/// A piece of the title of a row.
struct Piece {
    words: String,
    size: f32,
    weight: FontWeight,
    color: Rgba,
    /// Space before it.
    gap: f32,
}

/// The number of a collection in a gray box beside its name. Colors already say where a window is.
struct Badge {
    number: String,
    /// Font size of the title, and of the number. Nobody can read smaller ones.
    title: f32,
    digits: f32,
}

impl Badge {
    fn new(number: usize, title: f32) -> Self {
        Self {
            number: number.to_string(),
            title,
            digits: (title * 0.8).max(SMALLEST_FONT),
        }
    }

    fn height(&self) -> f32 {
        (self.title * 1.22).round()
    }

    fn width(&self, measure: impl Fn(&str, f32, FontWeight) -> f32) -> f32 {
        let height = self.height();
        let digits = measure(&self.number, self.digits, SEMIBOLD);
        (digits + height * 0.45).ceil().max(height)
    }

    fn draw(self, p: Palette) -> Div {
        let height = self.height();
        div()
            .flex_none()
            .mt(px(((LINE * self.title - height) / 2.0).round()))
            .h(px(height))
            .min_w(px(height))
            .px(px((height * 0.225).floor()))
            .rounded(px(height * 0.28))
            .bg(p.ink(0.1))
            .text_center()
            .text_size(px(self.digits))
            .line_height(px(height))
            .font_weight(SEMIBOLD)
            .font_features(equal_digits())
            .text_color(p.label)
            .child(self.number)
    }
}

const SMALLEST_FONT: f32 = 9.0;
/// Where letters of size 1 stand in their line, from the top.
const BASELINE: f32 = 0.953;

/// All digits are as wide as each other.
fn equal_digits() -> FontFeatures {
    FontFeatures(Arc::new(vec![("tnum".to_owned(), 1)]))
}

impl Picture<'_> {
    /// `measure` tells how wide a text is with a font size and weight.
    pub fn geometry(&self, measure: impl Fn(&str, f32, FontWeight) -> f32) -> Geometry {
        let apps: Vec<usize> = self.rows.iter().map(|row| row.items.len()).collect();
        let current = self.rows.iter().position(|row| self.is_current(row));
        let last_line = if self.last_line().is_some() {
            LAST_LINE
        } else {
            0.0
        };
        let height = self.state.height - last_line;
        let space = Space::new(self.state.width, height, self.options);
        let layout = Layout::new(&space, &apps, current, |row, style| {
            self.title_width(&self.rows[row], style.title, &measure)
        });
        let layout = match self.room {
            Some(room) => layout.small(space.usage, room),
            None => layout,
        };
        let shapes = |(number, row): (usize, &Row)| {
            let style = layout.style(number);
            let shape = |(tile, scale): (&Tile, f32)| {
                let name_width = |size| measure(&tile.name, size, MEDIUM);
                let measure = |text: &str| measure(text, style.note, note_weight(tile));
                let second_line = (style.note_lines > 1)
                    .then(|| second_line(&tile.note, style.note, style.label, measure))
                    .flatten();
                let has_note = style.note_lines > 0 && !tile.note.is_empty();
                let lines = usize::from(has_note) + usize::from(second_line.is_some());
                let parts = style.parts(scale, lines);
                TileShape {
                    // In the settings, all names are small already.
                    name: if self.room.is_some() {
                        style.name
                    } else {
                        name_size(&tile.name, style.name, parts.label.1, name_width)
                    },
                    parts,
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

    /// Draws everything. `live_tile` and `live_title` add what the pointer can do with a part.
    pub fn panel(
        &self,
        geometry: &Geometry,
        live_tile: impl Fn(Stateful<Div>, &Row, usize) -> AnyElement,
        live_title: impl Fn(Stateful<Div>, &Row) -> AnyElement,
    ) -> Stateful<Div> {
        let p = if self.room.is_some() {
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
        for (number, row) in self.rows.iter().enumerate() {
            if row.items.is_empty() {
                parts.push(self.empty(number, row, geometry, hidden, p));
            }
            for index in 0..row.items.len() {
                let (left, top) = layout.tile(number, index);
                let tile = self
                    .tile(row, (number, index), geometry, p)
                    .id(("switcher-item", number * 1000 + index))
                    .absolute()
                    .left(px(left))
                    .top(px(top - hidden));
                parts.push(live_tile(tile, row, index));
            }
        }
        for (number, row) in self.rows.iter().enumerate() {
            let style = layout.style(number);
            let title = self
                .title(row, style, p)
                .id(("switcher-title", number))
                .h_full()
                .max_w_full()
                // A click beside a title that leads somewhere else closes the switcher.
                .when(!self.leads_to_settings(row), |title| title.w_full());
            let place = div()
                .absolute()
                .left(px(CORNER))
                .right(px(CORNER))
                .top(px(layout.title_top(number) - hidden))
                .h(px(style.title_height()))
                .flex()
                .justify_center()
                .child(live_title(title, row));
            parts.push(place.into_any_element());
        }
        let lines = self.connections(layout, hidden);
        div()
            .id("switcher-panel")
            .w(px(geometry.width))
            .h(px(geometry.height))
            .overflow_hidden()
            .text_color(p.label)
            .when(self.room.is_none(), |element| {
                let edge = div()
                    .absolute()
                    .inset_0()
                    .rounded(px(CORNER))
                    .border_1()
                    .border_color(p.ink(if p.dark { 0.14 } else { 0.08 }));
                element
                    .rounded(px(CORNER))
                    .bg(self.palette.panel(self.blurred))
                    .child(edge)
            })
            .when(!lines.is_empty(), |element| {
                element.child(draw_lines(lines, layout.spacing.line, p))
            })
            .children(parts)
            .when_some(self.last_line().map(str::to_owned), |element, line| {
                let edge = layout.spacing.edge;
                element.child(
                    div()
                        .absolute()
                        .left(px(edge))
                        .right(px(edge))
                        .top(px(layout.height - edge + 5.0))
                        .truncate()
                        .text_center()
                        .text_color(p.secondary)
                        .text_size(px(LAST_LINE_FONT))
                        .line_height(px(LAST_LINE - 7.0))
                        .child(line),
                )
            })
    }

    fn is_current(&self, row: &Row) -> bool {
        row.id == self.state.selected_row
    }

    /// A message, or the title of the selected window if the switcher shows them one by one. The line
    /// stays there without a title, so that the panel keeps its size. The small switcher has no room for
    /// it.
    fn last_line(&self) -> Option<&str> {
        if self.room.is_some() {
            return None;
        }
        if !self.state.notice.is_empty() {
            return Some(&self.state.notice);
        }
        let row = self.rows.iter().find(|row| self.is_current(row));
        let tile = row.and_then(|row| row.items.get(self.state.selected_index.max(0) as usize));
        let title = tile.map_or("", |tile| tile.title.as_str());
        self.options.group_windows.then_some(title)
    }

    /// Whether a click on the title goes to the settings: from the apps that wait for a place, unless the
    /// user is typing.
    fn leads_to_settings(&self, row: &Row) -> bool {
        row.kind == RowKind::Unsorted && self.is_current(row) && self.state.query.is_empty()
    }

    /// Only collections have a number.
    fn badge(&self, row: &Row, size: f32) -> Option<Badge> {
        (row.kind == RowKind::Collection).then(|| Badge::new(row.number, size))
    }

    /// The name, and beside the current one its desktops and what the user types, or an arrow. `size` is
    /// the font size of the name.
    fn title_pieces(&self, row: &Row, size: f32, p: Palette) -> Vec<Piece> {
        let current = self.is_current(row);
        let weight = if current { SEMIBOLD } else { MEDIUM };
        let is_collection = row.kind == RowKind::Collection;
        let piece = |words: String, color, gap| Piece {
            words,
            size,
            weight,
            color,
            gap: gap * size,
        };
        let name_gap = if is_collection { 0.56 } else { 0.0 };
        let mut pieces = vec![piece(row.label.clone(), p.label, name_gap)];
        if !current {
            return pieces;
        }
        if is_collection && !row.desktops.is_empty() {
            pieces.push(Piece {
                size: (size * 0.72).max(SMALLEST_FONT),
                weight: MEDIUM,
                ..piece(row.desktops.clone(), p.secondary, 0.6)
            });
        }
        if self.leads_to_settings(row) {
            pieces.push(piece("›".to_owned(), p.tertiary, 0.28));
        } else if !self.state.query.is_empty() {
            let query = format!("Search: {}", self.state.query);
            pieces.push(piece(query, p.accent, 0.56));
        }
        pieces
    }

    fn title_width(
        &self,
        row: &Row,
        size: f32,
        measure: &impl Fn(&str, f32, FontWeight) -> f32,
    ) -> f32 {
        let badge = self.badge(row, size);
        let pieces = self.title_pieces(row, size, self.palette);
        let pieces = pieces.iter();
        badge.map_or(0.0, |badge| badge.width(measure))
            + pieces
                .map(|piece| piece.gap + measure(&piece.words, piece.size, piece.weight))
                .sum::<f32>()
    }

    fn title(&self, row: &Row, style: &RowStyle, p: Palette) -> Div {
        let size = style.title;
        let pieces = self.title_pieces(row, size, p);
        let pieces = pieces.into_iter().enumerate().map(|(index, piece)| {
            let text = div()
                .ml(px(piece.gap))
                .mt(px(BASELINE * (size - piece.size)))
                .text_size(px(piece.size))
                .line_height(px(LINE * piece.size))
                .font_weight(piece.weight)
                .text_color(piece.color)
                .child(piece.words);
            // Only the name can get shorter.
            if index == 0 {
                text.min_w_0().truncate()
            } else {
                text.flex_none().whitespace_nowrap()
            }
        });
        div()
            .flex()
            .items_start()
            .justify_center()
            .when(!self.is_current(row), |element| {
                element.opacity(style.dimmed)
            })
            .children(self.badge(row, size).map(|badge| badge.draw(p)))
            .children(pieces)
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
        let style = layout.style(number);
        let height = style.tile.1;
        let current = self.is_current(row);
        div()
            .absolute()
            .left_0()
            .right_0()
            .top(px(layout.icons_top(number) - hidden))
            .h(px(height))
            .line_height(px(height))
            .text_center()
            .text_size(px(style.message))
            .text_color(p.tertiary)
            .when(!current, |element| element.opacity(style.dimmed))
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
        let TileShape {
            parts,
            name,
            second_line,
        } = &geometry.tiles[number][index];
        let (width, height) = style.tile;
        let text = |top: f32, size: f32| {
            div()
                .absolute()
                .left(px(parts.label.0))
                .top(px(top))
                .w(px(parts.label.1))
                .h(px(style.line_height(size)))
                .truncate()
                .text_center()
                .text_size(px(size))
                .line_height(px(LINE * size))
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
        let number = number_key(index, current).filter(|_| style.has_names);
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
                .inset(px(style.border))
                .rounded(px(style.corner))
        };
        let open = tile.running || tile.mark == Mark::Blue;
        let icon = if self.room.is_some() {
            sharp_icon
        } else {
            icon
        };
        let icon = icon(
            self.theme,
            &tile.icon,
            &tile.name,
            parts.icon,
            if open { 1.0 } else { 0.55 },
            p,
        );
        div()
            .w(px(width))
            .h(px(height))
            .opacity(strength(row, tile, current, style.dimmed))
            .when(selected, |element| {
                let strength = if tile.mark == Mark::Red { 0.18 } else { 0.22 };
                element.child(frame().bg(p.accent.alpha(strength)))
            })
            .when_some(mark, |element, (color, area, border, width)| {
                element.child(
                    frame()
                        .bg(color.alpha(area))
                        .border(px(width))
                        .border_color(color.alpha(border)),
                )
            })
            .child(
                div()
                    .absolute()
                    .left(px(((width - parts.icon) / 2.0).floor()))
                    .top(px(parts.icon_top))
                    .child(icon),
            )
            .when(style.has_names, |element| {
                element.child(
                    text(parts.name_top + BASELINE * (style.name - name), *name)
                        .font_weight(MEDIUM)
                        .child(tile.name.clone()),
                )
            })
            .when(style.has_names && style.note_lines > 0, |element| {
                element
                    .child(note(0, first))
                    .children(second.map(|second| note(1, second)))
            })
            .when_some(number, |element, number| {
                let size = (style.note - 0.5).max(8.0);
                element.child(
                    div()
                        .absolute()
                        .top(px(style.border + 1.0))
                        .right(px(style.border + 5.0))
                        .w(px(18.0))
                        .text_right()
                        .text_size(px(size))
                        .line_height(px(LINE * size))
                        .font_weight(SEMIBOLD)
                        .font_features(equal_digits())
                        .text_color(p.ink(if selected { 0.98 } else { 0.85 }))
                        .child(number),
                )
            })
    }

    /// Lines from apps of Quick Access to the same apps in the collection. Only apps with a window of
    /// their own in every collection have one.
    fn connections(&self, layout: &Layout, hidden: f32) -> Vec<Line> {
        let quick = self.rows.iter().position(is_quick);
        let quick = quick.filter(|_| self.options.connect_duplicates);
        // With Quick Access selected, there is only the collection that one came from.
        let from_quick = self
            .rows
            .iter()
            .any(|row| self.is_current(row) && is_quick(row));
        let home = self
            .rows
            .iter()
            .position(|row| !is_quick(row) && (from_quick || self.is_current(row)));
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

fn is_quick(row: &Row) -> bool {
    row.kind == RowKind::Quick
}

/// Everything except for the current row steps back.
fn strength(row: &Row, tile: &Tile, current: bool, dimmed: f32) -> f32 {
    match (is_quick(row), tile.mark) {
        (true, Mark::Blue) => 1.0,
        (true, _) if tile.running => 0.76,
        (true, _) => 0.48,
        (false, _) if current => 1.0,
        (false, _) => dimmed,
    }
}

#[derive(Debug, PartialEq)]
struct Line {
    from: (f32, f32),
    to: (f32, f32),
}

fn draw_lines(lines: Vec<Line>, width: f32, p: Palette) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            let place = |x: f32, y: f32| {
                let origin = bounds.origin;
                point(origin.x + px(x), origin.y + px(y))
            };
            let mut curves = PathBuilder::default().with_style(PathStyle::Stroke(StrokeOptions {
                line_width: width,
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
            desktops: "Desktops 1 and 4".to_owned(),
            kind: if number == 0 {
                RowKind::Quick
            } else {
                RowKind::Collection
            },
            items,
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
            room: None,
        };
        // About as wide as with a real font.
        let measure = |text: &str, size: f32, _| text.chars().count() as f32 * size * 0.6;
        look(&picture, &picture.geometry(measure))
    }

    /// The number of a row and all pieces of its title.
    fn title(rows: &[Row], state: &OverlayUpdate, row: usize) -> Vec<String> {
        check(rows, state, &Options::default(), |picture, _| {
            let row = &picture.rows[row];
            let number = picture.badge(row, 12.0).map(|badge| badge.number);
            let pieces = picture.title_pieces(row, 12.0, picture.palette);
            let words = pieces.into_iter().map(|piece| piece.words);
            number.into_iter().chain(words).collect()
        })
    }

    #[test]
    fn titles_name_the_collection_its_desktops_and_the_search() {
        let mut state = state("Work");
        assert_eq!(title(&rows(), &state, 2), ["1", "Work", "Desktops 1 and 4"]);
        assert_eq!(title(&rows(), &state, 1), ["3", "Study"]);
        assert_eq!(title(&rows(), &state, 0), ["@quick"]);
        state.query = "fi".to_owned();
        assert_eq!(
            title(&rows(), &state, 2),
            ["1", "Work", "Desktops 1 and 4", "Search: fi"]
        );
        assert_eq!(title(&rows(), &state, 1), ["3", "Study"]);
    }

    #[test]
    fn all_pieces_of_a_title_have_room_and_can_be_read() {
        let rows = rows();
        for size in [9.0, 12.0, 15.0, 30.0] {
            check(&rows, &state("Work"), &Options::default(), |picture, _| {
                let measure = |text: &str, size: f32, _| text.chars().count() as f32 * size * 0.6;
                let badge = picture.badge(&rows[2], size).unwrap();
                assert!(badge.digits >= 9.0 && badge.height() <= (LINE * size + 1.0).ceil());
                let pieces = picture.title_pieces(&rows[2], size, picture.palette);
                assert!(pieces.iter().all(|piece| piece.size >= 9.0));
                let gaps: f32 = pieces.iter().map(|piece| piece.gap).sum();
                let words = measure("Work", size, SEMIBOLD)
                    + measure("Desktops 1 and 4", pieces[1].size, MEDIUM);
                let expected = badge.width(measure) + gaps + words;
                let width = picture.title_width(&rows[2], size, &measure);
                assert!((width - expected).abs() < 0.01, "{width} {expected}");
            });
        }
    }

    #[test]
    fn apps_without_a_place_lead_to_the_page_that_sorts_them() {
        let mut rows = rows();
        rows[1].kind = RowKind::Unsorted;
        let leads = |state: &OverlayUpdate| {
            check(&rows, state, &Options::default(), |picture, _| {
                picture.leads_to_settings(&picture.rows[1])
            })
        };
        // Small, a click only selects the row.
        assert_eq!(title(&rows, &state("Work"), 1), ["Study"]);
        assert!(!leads(&state("Work")));
        let mut state = state("Study");
        assert_eq!(title(&rows, &state, 1), ["Study", "›"]);
        assert!(leads(&state));
        state.query = "fi".to_owned();
        assert_eq!(title(&rows, &state, 1), ["Study", "Search: fi"]);
        assert!(!leads(&state));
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
    fn long_names_get_a_little_smaller() {
        let size = |name: &str| {
            let letters = name.chars().count() as f32;
            name_size(name, 9.5, 66.0, |size| letters * size * 0.6)
        };
        assert_eq!(size("Files"), 9.5);
        assert_eq!(size("Image Viewer"), 9.0);
        assert_eq!(size("Google Chrome"), 8.0);
        // It is cut, because nobody could read it any smaller.
        assert_eq!(size("Remote Desktop Viewer"), 8.0);
    }

    #[test]
    fn long_notes_continue_on_a_second_line() {
        // 10 letters fit.
        fn lines(text: &str) -> Option<(&str, &str)> {
            let start = second_line(text, 12.0, 100.0, |text| text.len() as f32 * 10.0);
            start.map(|start| text.split_at(start))
        }
        assert_eq!(lines("Desktop 2"), None);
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
            strength(&rows[row], &rows[row].items[index], current, 0.5)
        };
        assert_eq!([strength(0, 0, false), strength(0, 1, false)], [1.0, 0.76]);
        assert_eq!([strength(1, 0, false), strength(1, 0, true)], [0.5, 1.0]);
    }
}
