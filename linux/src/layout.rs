//! Sizes and places in the switcher. The rules are the same as on the Mac, and both apps are tested
//! with `shared/fixtures/switcher-layout-cases.json`.
use crate::platform::{Options, Row, RowKind};

/// The panel is this much wider than the icons.
const SIDES: f32 = 56.0;
/// Space that stays free around the panel, on both sides together.
const AROUND: f32 = 80.0;
/// Narrowest row and smallest panel.
const MIN_ROW: f32 = 224.0;
const MIN_PANEL: (f32, f32) = (280.0, 170.0);
/// Rounding must never push the last icon into the next line.
const MARGIN: f32 = 2.0;
/// Tiles have room for icons that are this much larger than usual. Even larger ones widen the tile.
const ROOM: f32 = 1.3;
/// Height of a line of text for a font size of 1, as with the system font of macOS.
pub const LINE: f32 = 603.0 / 512.0;
/// Sizes by use, compared to a usual icon, unless the user chose others.
const USAGE_RANGE: [f32; 2] = [0.7, 1.3];

/// How large the icons of a row are compared to usual ones: the more often an app was used, the larger.
pub fn icon_scales(row: &Row, options: &Options) -> Vec<f32> {
    let [low, high] = usage_range(options);
    let most = row.items.iter().map(|tile| tile.uses).max().unwrap_or(0);
    let scale = |uses: u32| {
        if !options.adaptive || most == 0 {
            return 1.0;
        }
        let share = libm::log1p(uses.into()) / libm::log1p(most.max(10).into());
        (high - (high - low) * (1.0 - share as f32)).min(high)
    };
    row.items
        .iter()
        .map(|tile| {
            let running = if row.kind == RowKind::Quick && tile.running {
                1.1
            } else {
                1.0
            };
            (scale(tile.uses) * running).min(high).max(low)
        })
        .collect()
}

fn usage_range(options: &Options) -> [f32; 2] {
    if options.adaptive {
        options.usage_range
    } else {
        USAGE_RANGE
    }
}

/// How many tiles fit into a line, and what they need.
fn columns(width: f32, tile: f32, gap: f32) -> usize {
    (((width.max(tile) + gap) / (tile + gap)) as usize).max(1)
}

fn line_width(columns: usize, tile: f32, gap: f32) -> f32 {
    columns as f32 * tile + columns.saturating_sub(1) as f32 * gap
}

/// The largest number between these two that fits, or the smallest one if none does.
fn largest([mut low, mut high]: [f32; 2], fits: impl Fn(f32) -> bool) -> f32 {
    if fits(low) {
        for _ in 0..18 {
            let middle = (low + high) / 2.0;
            if fits(middle) {
                low = middle;
            } else {
                high = middle;
            }
        }
    }
    low
}

/// Space around the rows, between two of them, and between a title and its icons.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Spacing {
    pub edge: f32,
    rows: f32,
    title: f32,
    /// How thick the lines between equal apps are.
    pub line: f32,
}

const SPACING: Spacing = Spacing {
    edge: 18.0,
    rows: 10.0,
    title: 5.0,
    line: 2.5,
};

/// Sizes of the parts of a row.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RowStyle {
    pub tile: (f32, f32),
    /// Size of an icon that is as large as usual.
    pub icon: f32,
    /// Font sizes of the title, of the names of the apps and of the notes below them.
    pub title: f32,
    pub name: f32,
    pub note: f32,
    /// Longer names and notes are cut.
    pub label: f32,
    /// Space between tiles, to the side and to the next line.
    pub gap: (f32, f32),
    /// Space between the icon, the name and the note.
    pub text_gap: f32,
    /// Whether it is the small switcher in the settings.
    is_small: bool,
    /// Space between the edge of a tile and its content.
    padding: f32,
    /// How far the border of a tile is from its edge, and how round it is.
    pub border: f32,
    pub corner: f32,
    /// How visible a row is that is not the current one.
    pub dimmed: f32,
    /// Whether the name and a note are below the icon, and a number beside it.
    pub has_names: bool,
    /// A long note continues on another line. Zero leaves out all notes.
    pub note_lines: usize,
    /// Font size of the words in a row without apps.
    pub message: f32,
}

/// The switcher on the display.
const USUAL: RowStyle = RowStyle {
    tile: (0.0, 0.0),
    icon: 0.0,
    title: 0.0,
    name: 0.0,
    note: 0.0,
    label: 0.0,
    gap: (0.0, 0.0),
    text_gap: 0.0,
    is_small: false,
    padding: 5.0,
    border: 3.0,
    corner: 12.0,
    dimmed: 0.5,
    has_names: true,
    note_lines: 2,
    message: 11.0,
};

/// Where the parts of a tile are.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TileParts {
    pub icon: f32,
    pub icon_top: f32,
    pub name_top: f32,
    pub note_top: f32,
    /// Left edge and width of the name and the note.
    pub label: (f32, f32),
}

impl RowStyle {
    /// `usage` is the size of the largest icon compared to a usual one.
    pub fn current(scale: f32, usage: f32) -> Self {
        let icon = 64.0 * scale;
        let more = icon * (usage - ROOM).max(0.0);
        let text = scale.clamp(0.85, 1.4);
        Self {
            tile: (112.0 * scale + more, 138.0 * scale + more),
            icon,
            title: 15.0 * scale,
            name: 11.0 * text,
            note: 9.0 * text,
            label: 104.0 * scale,
            gap: (14.0 * scale, 8.0 * scale),
            text_gap: 4.0 * scale,
            ..USUAL
        }
    }

    /// Every row except for the current one.
    pub fn other(usage: f32) -> Self {
        let more = 37.0 * (usage - ROOM).max(0.0);
        Self {
            tile: (74.0 + more, 75.0 + more),
            icon: 37.0,
            title: 12.0,
            name: 9.5,
            note: 9.0,
            label: 66.0,
            gap: (4.0, 5.0),
            text_gap: 2.0,
            note_lines: 0,
            ..USUAL
        }
    }

    pub fn title_height(&self) -> f32 {
        (LINE * self.title + if self.is_small { 1.0 } else { 4.0 }).ceil()
    }

    /// Height of a line of text with this font size.
    pub fn line_height(&self, size: f32) -> f32 {
        (LINE * size + if self.is_small { 0.0 } else { 2.0 }).ceil()
    }

    /// Height below the icon for the name and the lines of a note.
    fn text_height(&self, note_lines: usize) -> f32 {
        if !self.has_names {
            return 0.0;
        }
        let name = self.text_gap + self.line_height(self.name);
        if note_lines == 0 {
            return name;
        }
        name + self.text_gap + note_lines as f32 * self.line_height(self.note)
    }

    fn columns(&self, width: f32) -> usize {
        columns(width, self.tile.0, self.gap.0)
    }

    fn line_width(&self, columns: usize) -> f32 {
        line_width(columns, self.tile.0, self.gap.0)
    }

    /// Height of the title and all lines of icons.
    fn height(&self, apps: usize, width: f32, spacing: &Spacing) -> f32 {
        let lines = apps.max(1).div_ceil(self.columns(width));
        self.title_height() + spacing.title + line_width(lines, self.tile.1, self.gap.1)
    }

    /// `icon` compares the icon to a usual one. Large icons give way to the text. Whole points keep the
    /// edges of an icon sharp.
    pub fn parts(&self, icon: f32, note_lines: usize) -> TileParts {
        let (width, height) = self.tile;
        let text = self.text_height(note_lines);
        let room = (height - 2.0 * self.padding - text).floor().max(0.0);
        let icon = (self.icon * icon).round().min(room);
        let icon_top = ((height - icon - text) / 2.0).floor();
        let name_top = icon_top + icon + self.text_gap;
        let label = (width - 4.0).min(self.label);
        TileParts {
            icon,
            icon_top,
            name_top,
            note_top: name_top + self.line_height(self.name) + self.text_gap,
            label: (((width - label) / 2.0).floor(), label),
        }
    }
}

/// What the size of the switcher depends on.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Space {
    /// Size of the display.
    pub width: f32,
    pub height: f32,
    /// How small and how large the icons of the current row may get to fill the display.
    pub fit: Option<(f32, f32)>,
    /// Size of the largest icon compared to a usual one.
    pub usage: f32,
}

impl Space {
    pub fn new(width: f32, height: f32, options: &Options) -> Self {
        let [low, high] = options.fit_range;
        Self {
            width,
            height,
            fit: options.fit.then_some((low, high)),
            usage: usage_range(options)[1],
        }
    }
}

/// The size of the switcher and the places of its parts.
#[derive(Clone, Debug, PartialEq)]
pub struct Layout {
    pub width: f32,
    pub height: f32,
    /// Lines of the current row have at most this many apps.
    pub columns: usize,
    pub current: RowStyle,
    pub other: RowStyle,
    pub spacing: Spacing,
    /// Width of the space for icons.
    row: f32,
    current_row: Option<usize>,
    /// Number of apps and upper edge of every row.
    rows: Vec<(usize, f32)>,
}

impl Layout {
    /// `apps` has the number of apps of every row. `title_width` measures the title of a row.
    pub fn new(
        space: &Space,
        apps: &[usize],
        current_row: Option<usize>,
        title_width: impl Fn(usize, &RowStyle) -> f32,
    ) -> Self {
        let max_width = (space.width - AROUND).max(MIN_PANEL.0);
        let max_height = (space.height - AROUND).max(MIN_PANEL.1);
        let max_row = (max_width - SIDES).max(MIN_ROW);
        let usual = RowStyle::current(1.0, space.usage);
        let other = RowStyle::other(space.usage);
        let is_current = |row: usize| current_row == Some(row);

        let current_apps = current_row.map_or(1, |row| apps[row].max(1));
        let target = current_apps.min(usual.columns(max_row - MARGIN));
        let other_widths: Vec<f32> = (0..apps.len())
            .map(|row| {
                if is_current(row) {
                    return 0.0;
                }
                let columns = apps[row].max(1).min(other.columns(max_row));
                let icons = other.line_width(columns) + MARGIN;
                icons.max(title_width(row, &other).ceil()).min(max_row)
            })
            .collect();
        let widest_other = other_widths.iter().copied().fold(0.0, f32::max);
        let title = current_row.map_or(0.0, |row| title_width(row, &usual).ceil());
        let gaps = SPACING.rows * apps.len().saturating_sub(1) as f32;

        let fits = |scale: f32| {
            let style = RowStyle::current(scale, space.usage);
            let icons = style.line_width(target) + MARGIN;
            if icons > max_row {
                return false;
            }
            let width = icons.max((title * scale).ceil()).max(widest_other);
            let width = width.clamp(MIN_ROW, max_row);
            let rows: f32 = (0..apps.len())
                .map(|row| {
                    let style = if is_current(row) { &style } else { &other };
                    style.height(apps[row], width, &SPACING)
                })
                .sum();
            rows + gaps + 2.0 * SPACING.edge + MARGIN <= max_height
        };
        let scale = match space.fit {
            Some((low, high)) if current_row.is_some() => largest([low, high], fits),
            _ => 1.0,
        };

        let current = RowStyle::current(scale, space.usage);
        let current_width = current_row.map_or(0.0, |row| {
            let icons = current.line_width(target) + MARGIN;
            icons.max(title_width(row, &current).ceil())
        });
        let row = current_width.max(widest_other).clamp(MIN_ROW, max_row);
        let style = |index: usize| if is_current(index) { &current } else { &other };
        let heights: Vec<f32> = (0..apps.len())
            .map(|index| style(index).height(apps[index], row, &SPACING))
            .collect();
        let content = heights.iter().sum::<f32>() + gaps;
        let height = (content + 2.0 * SPACING.edge).clamp(MIN_PANEL.1, max_height);
        let top = ((height - content) / 2.0).floor().max(SPACING.edge);
        Self {
            width: (row + SIDES).clamp(MIN_PANEL.0, max_width),
            height,
            columns: current.columns(row),
            current,
            other,
            spacing: SPACING,
            row,
            current_row,
            rows: below_each_other(apps, &heights, top, SPACING.rows),
        }
    }

    pub fn style(&self, row: usize) -> &RowStyle {
        if self.current_row == Some(row) {
            &self.current
        } else {
            &self.other
        }
    }

    /// Upper edge of a title.
    pub fn title_top(&self, row: usize) -> f32 {
        self.rows[row].1
    }

    /// Upper edge of the icons below a title.
    pub fn icons_top(&self, row: usize) -> f32 {
        self.title_top(row) + self.style(row).title_height() + self.spacing.title
    }

    /// Left and upper edge of a tile. Every line is centered.
    pub fn tile(&self, row: usize, index: usize) -> (f32, f32) {
        let style = self.style(row);
        let columns = style.columns(self.row);
        let (line, column) = (index / columns, index % columns);
        let in_line = (self.rows[row].0 - line * columns).min(columns);
        let left = ((self.width - self.row) / 2.0).floor()
            + ((self.row - style.line_width(in_line)) / 2.0)
                .floor()
                .max(0.0);
        (
            left + column as f32 * (style.tile.0 + style.gap.0),
            self.icons_top(row) + line as f32 * (style.tile.1 + style.gap.1),
        )
    }

    /// How far everything moves up, so that a tile is visible on a display that is too small.
    pub fn scroll(&self, row: usize, index: usize) -> f32 {
        let bottom = self.tile(row, index).1 + self.style(row).tile.1;
        (bottom + self.spacing.edge - self.height).max(0.0)
    }
}

/// Number of apps and upper edge of every row.
fn below_each_other(apps: &[usize], heights: &[f32], top: f32, gap: f32) -> Vec<(usize, f32)> {
    let mut top = top;
    let rows = apps.iter().zip(heights).map(|(&apps, height)| {
        let edge = top;
        top += height + gap;
        (apps, edge)
    });
    rows.collect()
}

// The small switcher in the settings
//
// Everything gets smaller by the same factor, except for the texts, because nobody could read them any
// more. So the rows around the current one only show their icons, and names are left out where they have
// no room.

/// Fonts do not get smaller than this. The title of the current row stands out.
const SMALL_FONT: f32 = 9.0;
const SMALL_TITLE: f32 = 12.0;
/// Tiles are as wide as most names if there is room, and have no names if they would be narrower than
/// this.
const SMALL_TILE: [f32; 2] = [56.0, 100.0];
/// Names are not worth it if the icons get smaller than this because of them.
const SMALLEST_ICON: f32 = 24.0;
const SMALLEST_OTHER_ICON: f32 = 12.0;

impl Layout {
    /// The same rows as small as they have to be to fit into the room. `usage` is the size of the largest
    /// icon compared to a usual one.
    pub fn small(&self, usage: f32, room: (f32, f32)) -> Self {
        let named = self.largest_small(usage, room, true);
        let has_room = named.current.icon >= SMALLEST_ICON
            && named.current.tile.0 >= SMALL_TILE[0]
            && (named.other.icon >= SMALLEST_OTHER_ICON || self.rows.len() == 1);
        if has_room {
            named
        } else {
            self.largest_small(usage, room, false)
        }
    }

    fn largest_small(&self, usage: f32, room: (f32, f32), has_names: bool) -> Self {
        let small = |factor| self.smaller(factor, usage, room, has_names);
        small(largest([0.05, 1.0], |factor| {
            let layout = small(factor);
            layout.height <= room.1 && layout.row <= room.0
        }))
    }

    /// `factor` compares the icons to those on the display.
    fn smaller(&self, factor: f32, usage: f32, room: (f32, f32), has_names: bool) -> Self {
        let largest_icon = usage.max(ROOM);
        let current = self.small_current(factor, largest_icon, room, has_names);
        let other = small_other(factor, largest_icon);
        let spacing = Spacing {
            edge: 0.0,
            rows: (SPACING.rows * factor).floor().max(5.0),
            title: (SPACING.title * factor).floor().max(1.0),
            line: (SPACING.line * factor).max(1.25),
        };
        let apps: Vec<usize> = self.rows.iter().map(|(apps, _)| *apps).collect();
        let style = |row: usize| {
            if self.current_row == Some(row) {
                &current
            } else {
                &other
            }
        };
        // As many apps in a line as on the display.
        let widths = apps.iter().enumerate().map(|(row, apps)| {
            let columns = self.style(row).columns(self.row);
            style(row).line_width((*apps).max(1).min(columns))
        });
        let row = widths.fold(0.0, f32::max);
        let heights = apps.iter().enumerate();
        let heights = heights.map(|(index, apps)| style(index).height(*apps, row, &spacing));
        let heights: Vec<f32> = heights.collect();
        let gaps = spacing.rows * apps.len().saturating_sub(1) as f32;
        Self {
            width: room.0,
            height: heights.iter().sum::<f32>() + gaps,
            columns: current.columns(row),
            current,
            other,
            spacing,
            row,
            current_row: self.current_row,
            rows: below_each_other(&apps, &heights, 0.0, spacing.rows),
        }
    }

    fn small_current(
        &self,
        factor: f32,
        largest_icon: f32,
        room: (f32, f32),
        has_names: bool,
    ) -> RowStyle {
        const PADDING: f32 = 3.0;
        let usual = &self.current;
        let icon = usual.icon * factor;
        let tile = (icon * largest_icon).ceil() + 2.0 * PADDING;
        let name = (usual.name * factor).max(SMALL_FONT);
        let gap = |usual: f32| (usual * factor).floor().max(4.0);
        let mut style = RowStyle {
            tile: (tile, tile),
            icon,
            title: (usual.title * factor).max(SMALL_TITLE),
            name,
            note: (usual.note * factor).max(SMALL_FONT),
            label: tile,
            gap: (gap(usual.gap.0), gap(usual.gap.1)),
            text_gap: (usual.text_gap * factor).floor().max(1.0),
            is_small: true,
            padding: PADDING,
            border: 0.0,
            corner: (USUAL.corner * factor).max(7.0),
            dimmed: USUAL.dimmed,
            has_names,
            note_lines: 1,
            message: name,
        };
        if has_names {
            let apps = self.current_row.map_or(1, |row| self.rows[row].0.max(1));
            let columns = apps.min(self.columns) as f32;
            let room = ((room.0 + style.gap.0) / columns).floor() - style.gap.0;
            let width = room.min(SMALL_TILE[1]).max((usual.tile.0 * factor).floor());
            style.tile = (width, tile + style.text_height(1));
            style.label = width - 4.0;
        }
        style
    }
}

/// Only icons, so they can be larger than on the display, where they have names.
fn small_other(factor: f32, largest_icon: f32) -> RowStyle {
    const ICON: f32 = 44.0;
    const PADDING: f32 = 2.0;
    let icon = ICON * factor;
    let tile = (icon * largest_icon).ceil() + 2.0 * PADDING;
    let title = (12.0 * factor).max(SMALL_FONT);
    RowStyle {
        tile: (tile, tile),
        icon,
        title,
        name: title,
        note: title,
        label: 0.0,
        gap: ((8.0 * factor).floor().max(3.0), 3.0),
        text_gap: 0.0,
        is_small: true,
        padding: PADDING,
        border: 0.0,
        corner: (USUAL.corner * factor).max(6.0),
        dimmed: USUAL.dimmed,
        has_names: false,
        note_lines: 0,
        message: title,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::platform::Tile;
    use serde_json::Value;

    /// The cases with this name in the file that both apps share.
    fn cases(kind: &str) -> Vec<Value> {
        let path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../shared/fixtures/switcher-layout-cases.json"
        );
        let cases: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        cases[kind].as_array().unwrap().clone()
    }

    fn pair(value: &Value) -> (f32, f32) {
        let number = |index: usize| value[index].as_f64().unwrap() as f32;
        (number(0), number(1))
    }

    /// The switcher of a case, and the size of its largest icon. The names in these cases are short, so
    /// that only the icons count.
    fn layout(case: &Value) -> (Layout, f32) {
        let apps: Vec<usize> = serde_json::from_value(case["rows"].clone()).unwrap();
        let (width, height) = pair(&case["screen"]);
        let fit = case["fit"].as_bool().unwrap();
        let space = Space {
            width,
            height,
            fit: fit.then(|| pair(&case["fitRange"])),
            usage: pair(&case["usageRange"]).1,
        };
        let current = case["current"].as_u64().unwrap() as usize;
        let layout = Layout::new(&space, &apps, Some(current), |_, _| 60.0);
        (layout, space.usage)
    }

    #[test]
    fn the_small_switcher_is_the_same_as_on_the_mac() {
        for case in cases("smallCases") {
            let (layout, usage) = layout(&case);
            let room = pair(&case["room"]);
            let small = layout.small(usage, room);
            let (current, other) = (small.current, small.other);
            let expected = &case["expected"];
            assert_eq!(current.has_names, expected["names"], "{}", case["name"]);
            assert_eq!(
                small.columns as u64, expected["columns"],
                "{}",
                case["name"]
            );
            let near = |what: &str, actual: &[f32], expected: &Value| {
                let numbers = expected.as_array().cloned();
                let numbers = numbers.unwrap_or_else(|| vec![expected.clone()]);
                let mut pairs = actual.iter().zip(&numbers);
                let is_near = pairs
                    .all(|(one, other)| (f64::from(*one) - other.as_f64().unwrap()).abs() <= 0.1);
                assert!(
                    is_near && actual.len() == numbers.len(),
                    "{}, {what}: {actual:?} instead of {expected}",
                    case["name"]
                );
            };
            near("content", &[small.row, small.height], &expected["content"]);
            near("icon", &[current.icon], &expected["icon"]);
            near("tile", &<[f32; 2]>::from(current.tile), &expected["tile"]);
            near("gap", &<[f32; 2]>::from(current.gap), &expected["gap"]);
            let fonts = [current.title, current.name, current.note];
            near("fonts", &fonts, &expected["fonts"]);
            if layout.rows.len() > 1 {
                let expected = &expected["other"];
                near("other icon", &[other.icon], &expected["icon"]);
                near(
                    "other tile",
                    &<[f32; 2]>::from(other.tile),
                    &expected["tile"],
                );
                near("other gap", &<[f32; 2]>::from(other.gap), &expected["gap"]);
                near("other title", &[other.title], &expected["title"]);
            }
            // Everything is inside, and nothing is too small to read.
            assert!(small.height <= room.1 && small.row <= room.0);
            assert!(
                fonts
                    .into_iter()
                    .chain([other.title])
                    .all(|size| size >= 9.0)
            );
        }
    }

    #[test]
    fn sizes_are_the_same_as_on_the_mac() {
        for case in cases("cases") {
            let name = &case["name"];
            let (layout, _) = layout(&case);
            let expected = &case["expected"];
            let near = |what: &str, actual: (f32, f32), expected: (f32, f32)| {
                assert!(
                    (actual.0 - expected.0).abs() <= 0.1 && (actual.1 - expected.1).abs() <= 0.1,
                    "{name}, {what}: {actual:?} instead of {expected:?}"
                );
            };
            near(
                "panel",
                (layout.width, layout.height),
                pair(&expected["panel"]),
            );
            near("tile", layout.current.tile, pair(&expected["tile"]));
            near(
                "small tile",
                layout.other.tile,
                pair(&expected["smallTile"]),
            );
            let icon = expected["icon"].as_f64().unwrap() as f32;
            near("icon", (layout.current.icon, 0.0), (icon, 0.0));
            assert_eq!(layout.columns as u64, expected["columns"], "{name}");
        }
    }

    fn space(width: f32, height: f32) -> Space {
        Space {
            width,
            height,
            fit: Some((1.0, 2.0)),
            usage: 1.3,
        }
    }

    #[test]
    fn every_line_is_centered_and_stays_inside() {
        let apps = [14, 31, 23];
        let layout = Layout::new(&space(1512.0, 944.0), &apps, Some(1), |_, _| 100.0);
        for (row, count) in apps.into_iter().enumerate() {
            let style = layout.style(row);
            let mut lines: Vec<(f32, f32, f32)> = Vec::new();
            for index in 0..count {
                let (left, top) = layout.tile(row, index);
                match lines.last_mut() {
                    Some(line) if line.0 == top => line.2 = left + style.tile.0,
                    _ => lines.push((top, left, left + style.tile.0)),
                }
            }
            for (top, left, right) in lines {
                assert!((left + right - layout.width).abs() <= 4.0, "row {row}");
                let edge = layout.spacing.edge;
                assert!(left >= edge && top + style.tile.1 <= layout.height - edge);
            }
        }
        assert_eq!(layout.tile(1, 11).0, layout.tile(1, 0).0);
        assert!(layout.tile(1, 11).1 > layout.tile(1, 0).1);
    }

    #[test]
    fn a_long_title_widens_the_panel_up_to_the_display() {
        let short = Layout::new(&space(1600.0, 1000.0), &[1], Some(0), |_, _| 50.0);
        assert!((short.width - 282.0).abs() < 0.01);
        let long = Layout::new(&space(1600.0, 1000.0), &[1], Some(0), |_, _| 700.4);
        assert_eq!(long.width, 701.0 + SIDES);
        let endless = Layout::new(&space(1600.0, 1000.0), &[1], Some(0), |_, _| 9000.0);
        assert_eq!(endless.width, 1600.0 - AROUND);
    }

    #[test]
    fn small_displays_scroll_to_the_selected_app() {
        let apps = [4, 40];
        let layout = Layout::new(&space(900.0, 560.0), &apps, Some(1), |_, _| 50.0);
        assert_eq!(layout.scroll(1, 0), 0.0);
        let moved = layout.scroll(1, 39);
        let bottom = layout.tile(1, 39).1 + layout.current.tile.1;
        assert_eq!(bottom - moved, layout.height - layout.spacing.edge);
    }

    #[test]
    fn apps_that_are_used_often_are_larger() {
        let mut options = Options {
            adaptive: true,
            usage_range: [0.5, 1.5],
            ..Options::default()
        };
        let mut row = Row {
            items: [0, 3, 40]
                .map(|uses| Tile {
                    uses,
                    ..Tile::default()
                })
                .to_vec(),
            ..Row::default()
        };
        let scales = icon_scales(&row, &options);
        assert_eq!((scales[0], scales[2]), (0.5, 1.5));
        assert!(scales[1] > 0.8 && scales[1] < 1.0, "{scales:?}");

        // A running app of Quick Access is a little larger, but not larger than allowed.
        row.kind = RowKind::Quick;
        for tile in &mut row.items {
            tile.running = true;
        }
        let running = icon_scales(&row, &options);
        assert!((running[0] - 0.55).abs() < 0.001 && running[2] == 1.5);

        // The first start of an app does not make it as large as possible.
        row.kind = RowKind::Collection;
        row.items.truncate(2);
        assert!(icon_scales(&row, &options)[1] < 1.2);
        row.items.truncate(1);
        assert_eq!(icon_scales(&row, &options), [1.0]);

        options.adaptive = false;
        row.items[0].uses = 9;
        assert_eq!(icon_scales(&row, &options), [1.0]);
        assert_eq!(Space::new(1000.0, 800.0, &options).usage, 1.3);
    }

    #[test]
    fn icons_give_way_to_the_text() {
        let style = RowStyle::current(1.0, 1.3);
        let usual = style.parts(1.0, 0);
        assert_eq!(usual.icon, 64.0);
        // The content is in the middle of the tile.
        let bottom = usual.name_top + style.line_height(style.name);
        assert!((usual.icon_top - (style.tile.1 - bottom)).abs() <= 1.0);
        for lines in 0..=2 {
            let parts = style.parts(1.3, lines);
            let bottom = if lines == 0 {
                parts.name_top + style.line_height(style.name)
            } else {
                parts.note_top + lines as f32 * style.line_height(style.note)
            };
            let edge = style.padding;
            assert!(parts.icon_top >= edge && bottom <= style.tile.1 - edge + 1.0);
        }
        assert!(style.parts(3.0, 2).icon < 3.0 * 64.0);
    }
}
