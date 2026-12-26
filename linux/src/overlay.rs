use crate::platform::{Connection, Options, OverlayUpdate, Row, Tile, UiCommand, monotonic_micros};
use crate::style::{BOLD, MEDIUM, Palette, icon, tooltip_view};
use gpui::{
    AccessibleAction, AnyElement, Context, Div, FocusHandle, KeyDownEvent, Modifiers,
    MouseMoveEvent, PathBuilder, Pixels, Point, Render, Rgba, Role, Stateful, Window, canvas, div,
    phi, point, prelude::*, px, rgb,
};
use std::cell::Cell;
use std::rc::Rc;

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

    fn picture(&self, screen: f32) -> Picture<'_> {
        Picture {
            rows: &self.rows,
            state: &self.state,
            options: &self.options,
            palette: self.palette,
            theme: &self.theme,
            screen,
            scale: 1.0,
            mark_quick: false,
        }
    }

    /// Lets the pointer and screen readers use a tile.
    fn live_tile(
        &self,
        element: Stateful<Div>,
        row: &Row,
        index: usize,
        note: &Note,
        cx: &Context<Self>,
    ) -> AnyElement {
        let tile = &row.items[index];
        let active = row.id == self.state.selected_row;
        let selected = active && self.state.selected_index == index as i32;
        let color = self.palette;
        let row_id = row.id.clone();
        let token = tile.token.clone();
        let click = self.bridge.clone();
        let accessible = self.bridge.clone();
        let session = self.session;
        let click_row = row_id.clone();
        let click_token = token.clone();
        let action_row = row_id.clone();
        let action_token = token.clone();
        let name = &tile.name;
        let placement = if tile.location.is_empty() {
            &note.place
        } else {
            &tile.location
        };
        let accessible_name = if tile.title.is_empty() || tile.title == tile.name {
            format!("{name}, {placement}")
        } else {
            format!("{name}, {}, {placement}", tile.title)
        };
        let tile_tooltip = {
            let mut detail = Vec::new();
            if !tile.title.is_empty() && tile.title != tile.name {
                detail.push(tile.title.clone());
            }
            if let Some(target) = &note.arrow {
                detail.push(format!("{placement} {target}"));
            } else {
                detail.push(placement.clone());
            }
            if !tile.window.is_empty() {
                detail.push("Enter or click to focus · Ctrl+M move · Ctrl+P pin".to_owned());
            } else if tile.can_launch {
                detail.push("Enter or click to launch".to_owned());
            }
            format!("{name}\n{}", detail.join("\n"))
        };
        element
            .role(Role::ListBoxOption)
            .aria_label(accessible_name)
            .aria_selected(selected)
            .when(selected, |element| element.aria_active_descendant())
            .when_some(number_key(index, active), |element, number| {
                element.aria_keyshortcuts(number)
            })
            .when(!selected, move |element| {
                element.hover(move |style| style.bg(color.select.alpha(0.22)))
            })
            .tooltip(tooltip_view(tile_tooltip, color))
            .cursor_pointer()
            .on_mouse_move(cx.listener(move |me, event: &MouseMoveEvent, _, _| {
                if me.pointer.is_some_and(|last| last != event.position) {
                    me.bridge.send(UiCommand::Pick {
                        session,
                        row: row_id.clone(),
                        token: token.clone(),
                        activate: false,
                    });
                }
            }))
            .on_click(move |_, _, _| {
                click.send(UiCommand::Pick {
                    session,
                    row: click_row.clone(),
                    token: click_token.clone(),
                    activate: true,
                });
            })
            .on_a11y_action(AccessibleAction::Click, move |_, _, _| {
                accessible.send(UiCommand::Pick {
                    session,
                    row: action_row.clone(),
                    token: action_token.clone(),
                    activate: true,
                });
            })
            .into_any_element()
    }

    /// Lets the pointer and screen readers use the name of a row.
    fn live_title(&self, element: Stateful<Div>, row: &Row) -> AnyElement {
        let color = self.palette;
        let bridge = self.bridge.clone();
        let session = self.session;
        let id = row.id.clone();
        let tip = if row.quick {
            "Switch to Quick Access row (Alt).".to_owned()
        } else if row.id == self.state.selected_row {
            format!("Active row: {}. Use ↑/↓ to browse collections.", row.label)
        } else {
            format!("Switch to {} collection row.", row.label)
        };
        element
            .role(Role::Button)
            .cursor_pointer()
            .hover(move |style| style.bg(color.hover.alpha(0.35)))
            .tooltip(tooltip_view(tip, color))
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
        let viewport = f32::from(window.viewport_size().width);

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
        let picture = self.picture(viewport);
        let panel = picture
            .panel(
                &picture.geometry(),
                |element, row, index, note| self.live_tile(element, row, index, note, cx),
                |element, row| self.live_title(element, row),
            )
            .role(Role::ListBox)
            .aria_label("Desktop Collections switcher")
            .on_mouse_down_out(cx.listener(|me, _, _, _| {
                me.bridge.send(UiCommand::Cancel {
                    session: me.session,
                });
            }));
        div()
            .id("switcher")
            .size_full()
            .flex()
            .items_center()
            .justify_center()
            .font_family("Inter")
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

/// The number that selects an app of the current row.
fn number_key(index: usize, active: bool) -> Option<String> {
    (index < 10 && active).then(|| ((index + 1) % 10).to_string())
}

/// What the switcher looks like. The settings draw a small one with the same code.
pub struct Picture<'a> {
    pub rows: &'a [Row],
    pub state: &'a OverlayUpdate,
    pub options: &'a Options,
    pub palette: Palette,
    pub theme: &'a str,
    /// Width of the display.
    pub screen: f32,
    /// 1 is the size on the display.
    pub scale: f32,
    /// Draws a ring around the apps of Quick Access.
    pub mark_quick: bool,
}

/// The size of the switcher before it is scaled.
pub struct Geometry {
    layouts: Vec<Layout>,
    pub width: f32,
    pub height: f32,
}

/// What a tile says about the window of its app.
pub struct Note {
    place: String,
    arrow: Option<String>,
    accent: Option<Rgba>,
}

impl Picture<'_> {
    pub fn geometry(&self) -> Geometry {
        let limit = row_width(self.screen);
        let layouts: Vec<_> = self
            .rows
            .iter()
            .map(|row| {
                let active = self.is_active(row);
                let selected = if active {
                    self.state.selected_index.max(0) as usize
                } else {
                    0
                };
                layout(row.items.len(), active, selected, limit)
            })
            .collect();
        let widest = layouts
            .iter()
            .map(|layout| layout.width)
            .fold(0.0, f32::max);
        let width = (widest + 52.0)
            .max(if self.state.query.is_empty() {
                180.0
            } else {
                282.0
            })
            .min(limit + 52.0);
        let rows = self.rows.iter();
        let rows: f32 = rows
            .map(|row| ROW_TITLE + tile_height(self.is_active(row)))
            .sum();
        let gaps = ROW_GAP * self.rows.len().saturating_sub(1) as f32;
        let line = if self.last_line().is_empty() {
            0.0
        } else {
            ROW_GAP + LAST_LINE
        };
        Geometry {
            layouts,
            width,
            height: 2.0 * (PANEL_TOP + 1.0) + rows + gaps + line,
        }
    }

    /// Draws everything. `live_tile` and `live_title` add what the pointer can do with a part.
    pub fn panel(
        &self,
        geometry: &Geometry,
        live_tile: impl Fn(Stateful<Div>, &Row, usize, &Note) -> AnyElement,
        live_title: impl Fn(Stateful<Div>, &Row) -> AnyElement,
    ) -> Stateful<Div> {
        let color = self.palette;
        let lines = if self.options.connect_duplicates {
            connections(self.rows, &geometry.layouts, self.state, PANEL_TOP)
        } else {
            Vec::new()
        };
        let mark_row = self.mark_quick && self.has_quick_row();
        let rows = self
            .rows
            .iter()
            .zip(&geometry.layouts)
            .map(|(row, layout)| {
                div()
                    .id(format!("switcher-row-{}", row.id))
                    .relative()
                    .flex()
                    .flex_col()
                    .items_center()
                    .gap(self.length(3.0))
                    .when(mark_row && row.quick, |element| {
                        element.child(self.ring(-7.0, 12.0))
                    })
                    .child(live_title(self.title(row, geometry.width), row))
                    .child(self.tiles(row, layout, &live_tile))
            });
        let last_line = self.last_line();
        div()
            .id("switcher-panel")
            .w(self.length(geometry.width))
            .max_h_full()
            .overflow_hidden()
            .relative()
            .flex()
            .flex_col()
            .items_center()
            .gap(self.length(ROW_GAP))
            .px(self.length(16.0))
            .py(self.length(PANEL_TOP))
            .rounded(self.length(15.0))
            .border(self.length(1.0))
            .border_color(color.overlay_line)
            .bg(color.overlay)
            .text_size(self.length(16.0))
            .line_height(phi())
            .when(!lines.is_empty(), |element| {
                element.child(draw_connections(lines, color, self.scale))
            })
            .children(rows)
            .when(!last_line.is_empty(), |element| {
                element.child(
                    div()
                        .w_full()
                        .truncate()
                        .text_center()
                        .text_color(color.dim)
                        .text_size(self.length(11.0))
                        .line_height(self.length(LAST_LINE))
                        .font_weight(MEDIUM)
                        .child(last_line),
                )
            })
    }

    fn length(&self, value: f32) -> Pixels {
        px(value * self.scale)
    }

    fn is_active(&self, row: &Row) -> bool {
        row.id == self.state.selected_row
    }

    fn has_quick_row(&self) -> bool {
        self.rows.iter().any(|row| row.quick)
    }

    /// A message, or the title and place of the selected window.
    fn last_line(&self) -> String {
        if !self.state.notice.is_empty() {
            return self.state.notice.clone();
        }
        let selection = &self.state.selection;
        let title = (selection.title != selection.name && !selection.title.is_empty())
            .then_some(selection.title.as_str());
        let location = (!selection.window.is_empty()).then_some(selection.location.as_str());
        title
            .into_iter()
            .chain(location)
            .collect::<Vec<_>>()
            .join(" · ")
    }

    fn ring(&self, inset: f32, radius: f32) -> Div {
        div()
            .absolute()
            .inset(self.length(inset))
            .rounded(self.length(radius))
            .border(px(2.0))
            .border_color(self.palette.blue)
    }

    fn title(&self, row: &Row, width: f32) -> Stateful<Div> {
        let color = self.palette;
        let active = self.is_active(row);
        div()
            .id(format!("row-title-{}", row.id))
            .px(self.length(6.0))
            .rounded(self.length(4.0))
            .flex()
            .items_baseline()
            .justify_center()
            .gap(self.length(4.0))
            .h(self.length(18.0))
            .line_height(self.length(18.0))
            .text_size(self.length(if active { 14.0 } else { 12.0 }))
            .text_color(if active { color.text } else { color.dim })
            .font_weight(if active { BOLD } else { MEDIUM })
            .child(row.label.clone())
            .when(!row.position.is_empty(), |element| {
                element.child(
                    div()
                        .text_color(color.dim)
                        .child(format!("– {}", row.position)),
                )
            })
            .when(active && !self.state.query.is_empty(), |element| {
                element.child(
                    div()
                        .max_w(self.length((width * 0.46).max(96.0)))
                        .truncate()
                        .text_color(color.blue)
                        .child(format!("Search: {}", self.state.query)),
                )
            })
    }

    fn tiles(
        &self,
        row: &Row,
        layout: &Layout,
        live_tile: impl Fn(Stateful<Div>, &Row, usize, &Note) -> AnyElement,
    ) -> Div {
        let color = self.palette;
        let active = self.is_active(row);
        // Other rows step back through their icons. Their text stays readable.
        let strength = if active {
            1.0
        } else if row.quick {
            0.72
        } else {
            0.47
        };
        let more = |arrow: &'static str| {
            div()
                .absolute()
                .top(self.length(32.0))
                .text_color(color.dim)
                .child(arrow)
        };
        div()
            .relative()
            .flex()
            .gap(self.length(TILE_GAP))
            .justify_center()
            .h(self.length(tile_height(active)))
            .when(row.items.is_empty(), |element| {
                element.items_center().child(
                    div()
                        .text_color(color.dim)
                        .text_size(self.length(12.0))
                        .child(if active && !self.state.query.is_empty() {
                            "No matching apps"
                        } else {
                            "No apps"
                        }),
                )
            })
            .when(layout.start > 0, |element| {
                element.child(more("‹").left(self.length(-14.0)))
            })
            .when(layout.end < row.items.len(), |element| {
                element.child(more("›").right(self.length(-14.0)))
            })
            .children((layout.start..layout.end).map(|index| {
                let note = self.note(row, index);
                let tile = self.tile(row, index, layout.tile, strength, &note);
                live_tile(tile, row, index, &note)
            }))
    }

    fn note(&self, row: &Row, index: usize) -> Note {
        let tile = &row.items[index];
        let searching = !self.state.query.is_empty();
        let (status, arrow, accent) =
            status(tile, row, self.is_active(row), searching, self.palette);
        let place =
            if accent.is_none() && tile.window.is_empty() && tile.can_launch && !tile.running {
                if row.quick {
                    "Quick Access".to_owned()
                } else {
                    "Not running".to_owned()
                }
            } else {
                status
            };
        Note {
            place,
            arrow,
            accent,
        }
    }

    fn tile(
        &self,
        row: &Row,
        index: usize,
        width: f32,
        strength: f32,
        note: &Note,
    ) -> Stateful<Div> {
        let tile = &row.items[index];
        let active = self.is_active(row);
        let selected = active && self.state.selected_index == index as i32;
        let color = self.palette;
        let accent = note.accent;
        let text = if active || row.quick && !tile.window.is_empty() {
            color.text
        } else {
            color.dim
        };
        let icon_size = icon_size(self.options, width, tile.scale, active) * self.scale;
        let icon_opacity = strength
            * if tile.window.is_empty() {
                0.53
            } else if active || row.quick {
                1.0
            } else {
                0.84
            };
        let background = if selected {
            color.select
        } else {
            accent.map_or(rgba_clear(), |accent| accent.alpha(0.13 * strength))
        };
        let border = accent.map_or(rgba_clear(), |accent| accent.alpha(strength));
        let detail = |text: String| {
            div()
                .w_full()
                .truncate()
                .text_center()
                .text_size(self.length(if active { 10.0 } else { 8.5 }))
                .line_height(self.length(if active { 12.0 } else { 11.0 }))
                .text_color(accent.unwrap_or(color.dim))
                .child(text)
        };
        div()
            .id(("switcher-item", index))
            .w(self.length(width))
            .h(self.length(tile_height(active)))
            .flex_shrink_0()
            .flex()
            .flex_col()
            .items_center()
            .relative()
            .rounded(self.length(if active { 12.0 } else { 10.0 }))
            .border(self.length(1.0))
            .border_color(border)
            .bg(background)
            .when(
                self.mark_quick && tile.quick && !self.has_quick_row(),
                |element| element.child(self.ring(-1.0, 12.0)),
            )
            .when_some(number_key(index, active), |element, number| {
                element.child(
                    div()
                        .absolute()
                        .top(self.length(4.0))
                        .right(self.length(6.0))
                        .text_size(self.length(9.0))
                        .text_color(if selected { color.text } else { color.dim })
                        .child(number),
                )
            })
            .child(
                div()
                    .w_full()
                    .h(self.length(if active { 80.0 } else { 46.0 }))
                    .flex()
                    .items_center()
                    .justify_center()
                    .child(icon(
                        self.theme,
                        &tile.icon,
                        &tile.name,
                        icon_size,
                        icon_opacity,
                        color,
                    )),
            )
            .child(
                div()
                    .w_full()
                    .px(self.length(4.0))
                    .truncate()
                    .text_center()
                    .text_size(self.length(if active { 12.0 } else { 9.5 }))
                    .line_height(self.length(if active { 15.0 } else { 12.0 }))
                    .font_weight(if active { BOLD } else { MEDIUM })
                    .text_color(text)
                    .child(tile.name.clone()),
            )
            .child(
                detail(note.place.clone())
                    .px(self.length(4.0))
                    .font_weight(MEDIUM),
            )
            .when_some(note.arrow.clone(), |element, target| {
                element.child(detail(target).px(self.length(3.0)).font_weight(BOLD))
            })
    }
}

pub fn modifier_bits(mods: Modifiers) -> u8 {
    u8::from(mods.shift)
        | u8::from(mods.control) << 1
        | u8::from(mods.alt) << 2
        | u8::from(mods.platform) << 3
}

fn status(
    tile: &Tile,
    row: &Row,
    active: bool,
    searching: bool,
    p: Palette,
) -> (String, Option<String>, Option<Rgba>) {
    if active
        && searching
        && !tile.collection.is_empty()
        && tile.collection != row.id
        && !tile.destination.is_empty()
    {
        return (format!("Switch to {}", tile.destination), None, Some(p.red));
    }
    let location = if tile.compact_location.is_empty() {
        &tile.location
    } else {
        &tile.compact_location
    };
    if row.quick && !tile.window.is_empty() {
        return (format!("Open · {location}"), None, Some(p.shared));
    }
    if tile.unexpected || (!tile.local && !tile.suggested.is_empty()) {
        let suggested = if tile.compact_suggested.is_empty() {
            &tile.suggested
        } else {
            &tile.compact_suggested
        };
        let arrow = format!("→ {suggested}");
        return (
            location.clone(),
            Some(arrow),
            Some(if tile.unexpected { p.green } else { p.red }),
        );
    }
    (location.clone(), None, None)
}

fn rgba_clear() -> Rgba {
    rgb(0).alpha(0.0)
}

const PANEL_TOP: f32 = 22.0;
const ROW_GAP: f32 = 7.0;
/// The name of a row and the space below it.
const ROW_TITLE: f32 = 21.0;
const LAST_LINE: f32 = 14.0;
const TILE_GAP: f32 = 14.0;

/// Enough for the icon, the name and two lines that tell where the window is.
fn tile_height(active: bool) -> f32 {
    if active { 124.0 } else { 85.0 }
}

struct Layout {
    start: usize,
    end: usize,
    tile: f32,
    width: f32,
}

fn layout(count: usize, active: bool, selected: usize, limit: f32) -> Layout {
    let natural = if active { 107.0 } else { 70.0 };
    let minimum = if active { 72.0 } else { 50.0 };
    let slots = (((limit + TILE_GAP) / (minimum + TILE_GAP)) as usize).max(1);
    let shown = slots.min(count);
    let tile = ((limit + TILE_GAP) / shown.max(1) as f32 - TILE_GAP).clamp(minimum, natural);
    let start = selected
        .saturating_sub(shown / 2)
        .min(count.saturating_sub(shown));
    let width = shown as f32 * tile + shown.saturating_sub(1) as f32 * TILE_GAP;
    Layout {
        start,
        end: start + shown,
        tile,
        width,
    }
}

fn row_width(screen: f32) -> f32 {
    (screen - 76.0).max(160.0)
}

/// How wide a tile of the current collection is on a display.
pub fn tile_width(tiles: usize, screen: f32) -> f32 {
    layout(tiles, true, 0, row_width(screen)).tile
}

/// How large an app icon is. The settings show the same sizes.
pub fn icon_size(options: &Options, tile: f32, usage: f32, active: bool) -> f32 {
    let natural: f32 = if active { 64.0 } else { 37.0 };
    let usage = if options.adaptive {
        usage.clamp(0.55, 1.5)
    } else {
        1.0
    };
    let fit = if options.fit && active {
        (tile - 22.0).min(natural).clamp(
            options.icon_min.max(20.0),
            options.icon_max.max(options.icon_min).max(24.0),
        )
    } else {
        natural
    };
    (fit * usage)
        .clamp(17.0, tile - 12.0)
        .min(if active { 76.0 } else { 42.0 })
}

struct LinkLine {
    a: (f32, f32),
    b: (f32, f32),
}

fn connections(
    rows: &[Row],
    layouts: &[Layout],
    state: &OverlayUpdate,
    initial_y: f32,
) -> Vec<LinkLine> {
    let mut quick_tiles = Vec::new();
    let mut active_tiles = Vec::new();
    let mut y = initial_y;
    for (row, layout) in rows.iter().zip(layouts) {
        let active = row.id == state.selected_row;
        let height = tile_height(active);
        let tiles = if row.quick {
            Some(&mut quick_tiles)
        } else if row.id == state.selected_row || state.selected_row == "@quick" {
            Some(&mut active_tiles)
        } else {
            None
        };
        if let Some(tiles) = tiles {
            for index in layout.start..layout.end {
                let tile = &row.items[index];
                if tile.quick && tile.per_collection && !tile.window.is_empty() {
                    let x = -layout.width / 2.0
                        + layout.tile / 2.0
                        + (index - layout.start) as f32 * (layout.tile + TILE_GAP);
                    tiles.push((
                        tile,
                        x,
                        if row.quick {
                            y + 21.0 + height
                        } else {
                            y + 20.0
                        },
                    ));
                }
            }
        }
        y += ROW_TITLE + height + ROW_GAP;
    }
    quick_tiles
        .iter()
        .filter_map(|(tile, x, y)| {
            let (_, other_x, other_y) = active_tiles
                .iter()
                .find(|(other, _, _)| other.app == tile.app)?;
            Some(LinkLine {
                a: (*x, *y),
                b: (*other_x, *other_y),
            })
        })
        .collect()
}

fn draw_connections(lines: Vec<LinkLine>, p: Palette, scale: f32) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            let x = bounds.center().x;
            let y = bounds.origin.y;
            for line in &lines {
                let mut curve = PathBuilder::stroke(px(1.7 * scale));
                let (ax, ay) = (line.a.0 * scale, line.a.1 * scale);
                let (bx, by) = (line.b.0 * scale, line.b.1 * scale);
                let middle = (by + ay) / 2.0;
                curve.move_to(point(x + px(ax), y + px(ay)));
                curve.cubic_bezier_to(
                    point(x + px(bx), y + px(by)),
                    point(x + px(ax), y + px(middle)),
                    point(x + px(bx), y + px(middle)),
                );
                if let Ok(path) = curve.build() {
                    window.paint_path(path, p.shared.alpha(0.52));
                }
            }
        },
    )
    .absolute()
    .inset_0()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn fitting_keeps_the_selected_absolute_index_visible() {
        let row = layout(40, true, 37, 640.0);
        assert!(row.start <= 37 && row.end > 37);
        assert!(row.width <= 640.0);
        assert_eq!(layout(2, false, 0, 480.0).tile, 70.0);
    }

    #[test]
    fn the_size_is_known_before_anything_is_drawn() {
        let row = |id: &str, tiles: usize| Row {
            id: id.to_owned(),
            items: vec![Tile::default(); tiles],
            ..Row::default()
        };
        let rows = [row("study", 2), row("work", 3)];
        let mut state = OverlayUpdate {
            selected_row: "work".to_owned(),
            ..OverlayUpdate::default()
        };
        let options = Options::default();
        let size = |state: &OverlayUpdate, screen| {
            let picture = Picture {
                rows: &rows,
                state,
                options: &options,
                palette: Palette::new(true),
                theme: "",
                screen,
                scale: 0.5,
                mark_quick: false,
            };
            let size = picture.geometry();
            (size.width, size.height)
        };
        let rows_height = 85.0 + 124.0 + 2.0 * ROW_TITLE + ROW_GAP;
        let height = 2.0 * (PANEL_TOP + 1.0) + rows_height;
        // The size does not depend on the scale. The widest row counts.
        let width = 3.0 * 107.0 + 2.0 * TILE_GAP + 52.0;
        assert_eq!(size(&state, 1600.0), (width, height));
        assert!(size(&state, 300.0).0 < width);
        state.notice = "Saved.".to_owned();
        assert_eq!(size(&state, 1600.0).1, height + ROW_GAP + LAST_LINE);
    }

    #[test]
    fn icons_follow_the_space_and_the_usage() {
        let mut options = Options {
            fit: true,
            adaptive: true,
            icon_min: 32.0,
            icon_max: 56.0,
            ..Options::default()
        };
        let few = tile_width(5, 1600.0);
        assert_eq!(icon_size(&options, few, 1.0, true), 56.0);
        assert_eq!(icon_size(&options, few, 0.75, true), 42.0);
        assert_eq!(icon_size(&options, few, 1.5, true), 76.0);
        let many = tile_width(40, 1600.0);
        assert!(icon_size(&options, many, 1.0, true) < 56.0);
        options.adaptive = false;
        assert_eq!(icon_size(&options, few, 1.5, true), 56.0);
        options.fit = false;
        assert_eq!(icon_size(&options, few, 1.5, true), 64.0);
    }
}
