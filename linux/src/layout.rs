//! Sizes and places in the switcher. The rules are the same as on the Mac, and both apps are tested
//! with `shared/fixtures/switcher-layout-cases.json`.
use crate::platform::{Options, Row};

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
/// Space before the box with the apps that have no place, and between its border and its icons, if the
/// icons are as large as usual.
const BOX_GAP: f32 = 18.0;
const BOX_SIDE: f32 = 10.0;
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
            let running = if row.quick && tile.running { 1.1 } else { 1.0 };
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
    /// Space before the box with the apps that have no place, and between its border and its icons.
    /// Only the current row has one.
    box_gaps: (f32, f32),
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
            box_gaps: (BOX_GAP * scale, BOX_SIDE * scale),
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
            box_gaps: (0.0, 0.0),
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

    /// Width of the box with this many apps in a line.
    fn box_width(&self, columns: usize) -> f32 {
        if columns == 0 {
            return 0.0;
        }
        self.line_width(columns) + MARGIN + 2.0 * self.box_gaps.1
    }

    /// The most that the icons in the box can have if it is as wide as a row.
    fn space_in_box(&self, row: f32) -> f32 {
        row - 2.0 * self.box_gaps.1 - MARGIN
    }

    /// Left and upper edge of one of the tiles in this space. Every line is centered.
    fn place(&self, apps: usize, index: usize, space: IconSpace) -> (f32, f32) {
        let columns = self.columns(space.width);
        let (line, column) = (index / columns, index % columns);
        let in_line = (apps - line * columns).min(columns);
        let left = space.left + ((space.width - self.line_width(in_line)) / 2.0).max(0.0);
        (
            left + column as f32 * (self.tile.0 + self.gap.0),
            space.top + line as f32 * (self.tile.1 + self.gap.1),
        )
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

/// Where the lines of icons are.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct IconSpace {
    pub left: f32,
    pub width: f32,
    pub top: f32,
}

/// The box with the running apps that have no place.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct UnsortedBox {
    /// Whether it is beside the apps of the collection. Otherwise, it is below them.
    pub is_beside: bool,
    /// Lines have at most this many apps.
    pub columns: usize,
    pub left: f32,
    /// Upper edge of its title. The border is around the content.
    pub top: f32,
    pub width: f32,
    pub height: f32,
    apps: usize,
    icons: IconSpace,
}

/// How many apps the current row has, before it is known how large its icons are.
#[derive(Clone, Copy, Debug)]
struct Current {
    own: usize,
    /// Running apps that have no place.
    unsorted: usize,
    /// How many of them are in a line if the icons are as large as usual.
    own_columns: usize,
    unsorted_columns: usize,
    /// The box is beside the apps of the collection if both fit into one line, otherwise below them.
    is_beside: bool,
}

impl Current {
    /// `smallest` is the size of the icons that always has to be possible. `style` and `title_width`
    /// depend on the size.
    fn new(
        own: usize,
        unsorted: usize,
        max_row: f32,
        smallest: f32,
        style: impl Fn(f32) -> RowStyle,
        title_width: impl Fn(f32) -> f32,
    ) -> Self {
        let own = own.max(1);
        let scale = smallest.max(1.0);
        let (usual, large) = (style(1.0), style(scale));
        let icons = large.line_width(own) + MARGIN;
        let line = icons.max(title_width(scale)) + large.box_gaps.0 + large.box_width(unsorted);
        let columns_in_box = usual.columns(usual.space_in_box(max_row));
        Self {
            own,
            unsorted,
            own_columns: own.min(usual.columns(max_row - MARGIN)),
            unsorted_columns: unsorted.min(columns_in_box),
            is_beside: unsorted > 0 && line <= max_row,
        }
    }

    /// What the row needs, and what it takes if there is room. A title that is too long gets shorter,
    /// unless something is beside it.
    fn width(&self, style: &RowStyle, title: f32) -> (f32, f32) {
        let icons = style.line_width(self.own_columns) + MARGIN;
        let unsorted = style.box_width(self.unsorted_columns);
        if self.is_beside {
            let line = icons.max(title) + style.box_gaps.0 + unsorted;
            return (line, line);
        }
        let needed = icons.max(unsorted);
        (needed, needed.max(title))
    }

    /// Height of the apps with their titles, first of the collection and then of the box.
    fn heights(&self, style: &RowStyle, row: f32) -> (f32, f32) {
        if self.is_beside {
            let line = style.height(1, row);
            return (line, line);
        }
        let own = style.height(self.own, row);
        (own, style.height(self.unsorted, style.space_in_box(row)))
    }

    /// Puts the box beside or below the apps of the collection. Together with a box beside them, they
    /// are in the middle. `space` starts at the title of the row, and `edge` centers something.
    fn unsorted_box(
        &self,
        style: &RowStyle,
        space: &mut IconSpace,
        title: f32,
        edge: impl Fn(f32) -> f32,
    ) -> UnsortedBox {
        let (own_height, height) = self.heights(style, space.width);
        let columns = if self.is_beside {
            self.unsorted
        } else {
            let most = style.columns(style.space_in_box(space.width));
            self.unsorted.min(most)
        };
        let width = style.box_width(columns);
        let (left, top) = if self.is_beside {
            space.width = (style.line_width(self.own) + MARGIN).max(title);
            space.left = edge(space.width + style.box_gaps.0 + width);
            (space.left + space.width + style.box_gaps.0, space.top)
        } else {
            (edge(width), space.top + own_height + ROW_GAP)
        };
        UnsortedBox {
            is_beside: self.is_beside,
            columns,
            left,
            top,
            width,
            height,
            apps: self.unsorted,
            icons: IconSpace {
                left: left + style.box_gaps.1,
                width: width - 2.0 * style.box_gaps.1,
                top: top + title_height(style.title) + TITLE_GAP,
            },
        }
    }

    /// Height of everything.
    fn height(&self, style: &RowStyle, row: f32) -> f32 {
        let (own, unsorted) = self.heights(style, row);
        if self.is_beside || self.unsorted == 0 {
            own
        } else {
            own + ROW_GAP + unsorted
        }
    }
}

/// The size of the switcher and the places of its parts.
#[derive(Clone, Debug, PartialEq)]
pub struct Layout {
    pub width: f32,
    pub height: f32,
    /// Lines of the current collection have at most this many apps.
    pub columns: usize,
    pub current: RowStyle,
    pub other: RowStyle,
    /// Around the apps that have no place, if there are some.
    pub unsorted: Option<UnsortedBox>,
    current_row: Option<usize>,
    /// Number of apps in every row without those in the box, and the space for them.
    rows: Vec<(usize, IconSpace)>,
}

impl Layout {
    /// `apps` has the number of apps of every row, and `unsorted` how many without a place are next to
    /// the current one. `title_width` measures the title of a row.
    pub fn new(
        space: &Space,
        apps: &[usize],
        unsorted: usize,
        current_row: Option<usize>,
        title_width: impl Fn(usize, &RowStyle) -> f32,
    ) -> Self {
        let max_width = (space.width - AROUND).max(MIN_PANEL.0);
        let max_height = (space.height - AROUND).max(MIN_PANEL.1);
        let max_row = (max_width - SIDES).max(MIN_ROW);
        let style = |scale: f32| RowStyle::current(scale, space.usage);
        let other = RowStyle::other(space.usage);
        let is_current = |row: usize| current_row == Some(row);

        // Measuring a title again for every size would take too long.
        let title = current_row.map_or(0.0, |row| title_width(row, &style(1.0)).ceil());
        let title = |scale: f32| (title * scale).ceil().min(max_row);
        let smallest = space.fit.map_or(1.0, |(low, _)| low);
        let own = current_row.map_or(0, |row| apps[row]);
        let current = Current::new(own, unsorted, max_row, smallest, style, title);

        let others = || (0..apps.len()).filter(|&row| !is_current(row));
        let widest_other = others()
            .map(|row| {
                let columns = apps[row].max(1).min(other.columns(max_row));
                let icons = other.line_width(columns) + MARGIN;
                icons.max(title_width(row, &other).ceil()).min(max_row)
            })
            .fold(0.0, f32::max);
        let row_width = |current: f32| current.max(widest_other).clamp(MIN_ROW, max_row);
        let gaps = ROW_GAP * apps.len().saturating_sub(1) as f32;
        let content_height = |current: f32, row: f32| {
            let others: f32 = others().map(|index| other.height(apps[index], row)).sum();
            current + others + gaps
        };

        let fits = |scale: f32| {
            let style = style(scale);
            let (needed, wanted) = current.width(&style, title(scale));
            let row = row_width(wanted);
            let content = content_height(current.height(&style, row), row);
            needed <= max_row && content + 2.0 * EDGE + MARGIN <= max_height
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

        let style = style(scale);
        let title = current_row.map_or(0.0, |row| title_width(row, &style).ceil().min(max_row));
        let wanted = current_row.map_or(0.0, |_| current.width(&style, title).1);
        let row = row_width(wanted);
        let current_height = current_row.map_or(0.0, |_| current.height(&style, row));
        let content = content_height(current_height, row);
        let width = (row + SIDES).clamp(MIN_PANEL.0, max_width);
        let height = (content + 2.0 * EDGE).clamp(MIN_PANEL.1, max_height);

        let edge = |width_of_row: f32| ((width - width_of_row) / 2.0).floor();
        let mut top = ((height - content) / 2.0).floor().max(EDGE);
        let mut unsorted_box = None;
        let rows = (0..apps.len())
            .map(|index| {
                let mut space = IconSpace {
                    left: edge(row),
                    width: row,
                    top,
                };
                if is_current(index) {
                    if current.unsorted > 0 {
                        let found = current.unsorted_box(&style, &mut space, title, edge);
                        unsorted_box = Some(found);
                    }
                    space.top += title_height(style.title) + TITLE_GAP;
                    top += current_height + ROW_GAP;
                } else {
                    space.top += title_height(other.title) + TITLE_GAP;
                    top += other.height(apps[index], row) + ROW_GAP;
                }
                (apps[index], space)
            })
            .collect::<Vec<_>>();
        let own = current_row.map_or(row, |index| rows[index].1.width);
        Self {
            width,
            height,
            columns: style.columns(own),
            current: style,
            other,
            unsorted: unsorted_box,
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
        self.icons(row).top - TITLE_GAP - title_height(self.style(row).title)
    }

    /// The space for the apps that belong into a row.
    pub fn icons(&self, row: usize) -> IconSpace {
        self.rows[row].1
    }

    /// Left and upper edge of a tile. Those in the box come after the others.
    pub fn tile(&self, row: usize, index: usize) -> (f32, f32) {
        let style = self.style(row);
        let (own, icons) = self.rows[row];
        match &self.unsorted {
            Some(unsorted) if self.current_row == Some(row) && index >= own => {
                style.place(unsorted.apps, index - own, unsorted.icons)
            }
            _ => style.place(own, index, icons),
        }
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
            let unsorted = case["unsorted"].as_u64().unwrap_or(0) as usize;
            // The names in these cases are short, so that only the icons count.
            let layout = Layout::new(&space, &apps, unsorted, Some(current), |_, _| 60.0);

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

            let expected = &expected["unsorted"];
            assert_eq!(layout.unsorted.is_some(), expected.is_object(), "{name}");
            if let Some(unsorted) = layout.unsorted {
                assert_eq!(unsorted.is_beside, expected["beside"], "{name}");
                assert_eq!(unsorted.columns as u64, expected["columns"], "{name}");
                let width = expected["width"].as_f64().unwrap() as f32;
                near("box", (unsorted.width, 0.0), (width, 0.0));
            }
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
        let layout = Layout::new(&space(1512.0, 944.0), &apps, 0, Some(1), |_, _| 100.0);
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
    fn apps_without_a_place_are_in_a_box_of_their_own() {
        for (own, unsorted, is_beside) in
            [(3, 2, true), (0, 1, true), (9, 3, false), (14, 25, false)]
        {
            let apps = [4, own, 5];
            let place = |unsorted| {
                Layout::new(&space(1512.0, 944.0), &apps, unsorted, Some(1), |_, _| {
                    100.0
                })
            };
            let layout = place(unsorted);
            let found = layout.unsorted.unwrap();
            assert_eq!(found.is_beside, is_beside, "{own} and {unsorted}");
            assert_eq!(place(0).unsorted, None);

            // Everything is inside, and nothing covers something else.
            let (width, height) = layout.current.tile;
            let inside = |left: f32, top: f32| {
                left >= found.left
                    && left + width <= found.left + found.width
                    && top >= found.top
                    && top + height <= found.top + found.height + 0.01
            };
            for index in 0..own + unsorted {
                let (left, top) = layout.tile(1, index);
                assert_eq!(inside(left, top), index >= own, "{index} of {own}");
                assert!(left >= EDGE && left + width <= layout.width - EDGE);
                if index < own {
                    let is_before = left + width <= found.left;
                    assert!(if is_beside {
                        is_before
                    } else {
                        top + height < found.top
                    });
                }
            }
            let icons = layout.icons(1);
            if is_beside {
                assert_eq!(found.top, layout.title_top(1));
                let middle = (icons.left + found.left + found.width) / 2.0;
                assert!((middle - layout.width / 2.0).abs() <= 1.0);
            } else {
                let middle = found.left + found.width / 2.0;
                assert!((middle - layout.width / 2.0).abs() <= 1.0);
            }
            // The next row starts below it.
            assert!(layout.title_top(2) >= found.top + found.height + ROW_GAP - 0.01);
        }
    }

    #[test]
    fn a_long_title_leaves_no_room_beside_it() {
        let place = |title: f32| {
            let title = move |row: usize, style: &RowStyle| {
                if row == 1 {
                    title / 15.0 * style.title
                } else {
                    50.0
                }
            };
            Layout::new(&space(1512.0, 944.0), &[3, 2, 3], 2, Some(1), title)
        };
        let short = place(100.0);
        assert!(short.unsorted.unwrap().is_beside);
        assert_eq!(short.icons(1).width, short.current.line_width(2) + MARGIN);
        // The title is wider than the icons below it, and they stay in its middle.
        let wide = place(500.0);
        let found = wide.unsorted.unwrap();
        assert!(found.is_beside && wide.icons(1).width >= 500.0);
        let (first, _) = wide.tile(1, 0);
        let (last, _) = wide.tile(1, 1);
        let icons = wide.icons(1);
        let middle = (first + last + wide.current.tile.0) / 2.0;
        assert!((middle - icons.left - icons.width / 2.0).abs() < 0.01);
        assert!(!place(1300.0).unsorted.unwrap().is_beside);
    }

    #[test]
    fn a_long_title_widens_the_panel_up_to_the_display() {
        let short = Layout::new(&space(1600.0, 1000.0), &[1], 0, Some(0), |_, _| 50.0);
        assert!((short.width - 282.0).abs() < 0.01);
        let long = Layout::new(&space(1600.0, 1000.0), &[1], 0, Some(0), |_, _| 700.4);
        assert_eq!(long.width, 701.0 + SIDES);
        let endless = Layout::new(&space(1600.0, 1000.0), &[1], 0, Some(0), |_, _| 9000.0);
        assert_eq!(endless.width, 1600.0 - AROUND);
    }

    #[test]
    fn small_displays_scroll_to_the_selected_app() {
        let apps = [4, 40];
        let layout = Layout::new(&space(900.0, 560.0), &apps, 0, Some(1), |_, _| 50.0);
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
        row.quick = true;
        for tile in &mut row.items {
            tile.running = true;
        }
        let running = icon_scales(&row, &options);
        assert!((running[0] - 0.55).abs() < 0.001 && running[2] == 1.5);

        // The first start of an app does not make it as large as possible.
        row.quick = false;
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
