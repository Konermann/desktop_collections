//! Sizes and places in the switcher. The rules are the same as on the Mac, and both apps are tested
//! with `shared/fixtures/switcher-layout-cases.json`.
use crate::platform::{Options, Row, RowKind};

/// Space around the rows.
pub const EDGE: f32 = 18.0;
/// Space between two rows.
const ROW_GAP: f32 = 10.0;
/// Space between a title and its icons.
const TITLE_GAP: f32 = 5.0;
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
/// Space between the border of a tile and its content.
const TILE_EDGE: f32 = 5.0;
/// Height of a line of text for a font size of 1, as with the system font of macOS.
pub const LINE: f32 = 603.0 / 512.0;
/// Sizes by use, compared to a usual icon, unless the user chose others.
const USAGE_RANGE: [f32; 2] = [0.7, 1.3];

pub fn title_height(size: f32) -> f32 {
    (LINE * size + 4.0).ceil()
}

pub fn line_height(size: f32) -> f32 {
    (LINE * size + 2.0).ceil()
}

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
}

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
        }
    }

    /// Every row except for the current one.
    pub fn other(usage: f32) -> Self {
        let more = 37.0 * (usage - ROOM).max(0.0);
        Self {
            tile: (68.0 + more, 88.0 + more),
            icon: 37.0,
            title: 12.0,
            name: 8.0,
            note: 7.0,
            label: 62.0,
            gap: (8.0, 5.0),
            text_gap: 2.0,
        }
    }

    fn columns(&self, width: f32) -> usize {
        columns(width, self.tile.0, self.gap.0)
    }

    fn line_width(&self, columns: usize) -> f32 {
        line_width(columns, self.tile.0, self.gap.0)
    }

    /// Height of the title and all lines of icons.
    fn height(&self, apps: usize, width: f32) -> f32 {
        let lines = apps.max(1).div_ceil(self.columns(width));
        title_height(self.title) + TITLE_GAP + line_width(lines, self.tile.1, self.gap.1)
    }

    /// `icon` compares the icon to a usual one. Large icons give way to the text.
    pub fn parts(&self, icon: f32, note_lines: usize) -> TileParts {
        let (width, height) = self.tile;
        let name = line_height(self.name);
        let mut text = self.text_gap + name;
        if note_lines > 0 {
            text += self.text_gap + note_lines as f32 * line_height(self.note);
        }
        let room = (height - 2.0 * TILE_EDGE - text).floor().max(0.0);
        let icon = (self.icon * icon).min(room);
        let icon_top = ((height - icon - text) / 2.0).floor();
        let name_top = icon_top + icon + self.text_gap;
        let label = (width - 4.0).min(self.label);
        TileParts {
            icon,
            icon_top,
            name_top,
            note_top: name_top + name + self.text_gap,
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
        let gaps = ROW_GAP * apps.len().saturating_sub(1) as f32;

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
                    style.height(apps[row], width)
                })
                .sum();
            rows + gaps + 2.0 * EDGE + MARGIN <= max_height
        };
        let scale = match space.fit {
            Some((mut low, mut high)) if current_row.is_some() => {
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
            .map(|index| style(index).height(apps[index], row))
            .collect();
        let content = heights.iter().sum::<f32>() + gaps;
        let height = (content + 2.0 * EDGE).clamp(MIN_PANEL.1, max_height);
        let mut top = ((height - content) / 2.0).floor().max(EDGE);
        let rows = apps
            .iter()
            .zip(heights)
            .map(|(&apps, height)| {
                let edge = top;
                top += height + ROW_GAP;
                (apps, edge)
            })
            .collect();
        Self {
            width: (row + SIDES).clamp(MIN_PANEL.0, max_width),
            height,
            columns: current.columns(row),
            current,
            other,
            row,
            current_row,
            rows,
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
        self.title_top(row) + title_height(self.style(row).title) + TITLE_GAP
    }

    /// Left and upper edge of a tile. Every line is centered.
    pub fn tile(&self, row: usize, index: usize) -> (f32, f32) {
        let style = self.style(row);
        let columns = style.columns(self.row);
        let (line, column) = (index / columns, index % columns);
        let in_line = (self.rows[row].0 - line * columns).min(columns);
        let left = ((self.width - self.row) / 2.0).floor()
            + ((self.row - style.line_width(in_line)) / 2.0).max(0.0);
        (
            left + column as f32 * (style.tile.0 + style.gap.0),
            self.icons_top(row) + line as f32 * (style.tile.1 + style.gap.1),
        )
    }

    /// How far everything moves up, so that a tile is visible on a display that is too small.
    pub fn scroll(&self, row: usize, index: usize) -> f32 {
        let bottom = self.tile(row, index).1 + self.style(row).tile.1;
        (bottom + EDGE - self.height).max(0.0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::platform::Tile;
    use serde_json::Value;

    #[test]
    fn sizes_are_the_same_as_on_the_mac() {
        let path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../shared/fixtures/switcher-layout-cases.json"
        );
        let cases: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        for case in cases["cases"].as_array().unwrap() {
            let name = &case["name"];
            let pair = |value: &Value| -> (f32, f32) {
                let number = |index: usize| value[index].as_f64().unwrap() as f32;
                (number(0), number(1))
            };
            let apps: Vec<usize> = serde_json::from_value(case["rows"].clone()).unwrap();
            let (width, height) = pair(&case["screen"]);
            let space = Space {
                width,
                height,
                fit: case["fit"]
                    .as_bool()
                    .unwrap()
                    .then(|| pair(&case["fitRange"])),
                usage: pair(&case["usageRange"]).1,
            };
            let current = case["current"].as_u64().unwrap() as usize;
            // The names in these cases are short, so that only the icons count.
            let layout = Layout::new(&space, &apps, Some(current), |_, _| 60.0);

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
                assert!((left + right - layout.width).abs() <= 1.0, "row {row}");
                assert!(left >= EDGE && top + style.tile.1 <= layout.height - EDGE);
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
        assert_eq!(bottom - moved, layout.height - EDGE);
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
        let bottom = usual.name_top + line_height(style.name);
        assert!((usual.icon_top - (style.tile.1 - bottom)).abs() <= 1.0);
        for lines in 0..=2 {
            let parts = style.parts(1.3, lines);
            let bottom = if lines == 0 {
                parts.name_top + line_height(style.name)
            } else {
                parts.note_top + lines as f32 * line_height(style.note)
            };
            assert!(parts.icon_top >= TILE_EDGE && bottom <= style.tile.1 - TILE_EDGE + 1.0);
        }
        assert!(style.parts(3.0, 2).icon < 3.0 * 64.0);
    }
}
