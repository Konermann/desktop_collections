//! Rows of cells below a name, as round as possible, and the disc around them.
use super::geometry::{Point, Size};

pub struct DiscRows {
    pub radius: f64,
    /// The middle of the name, seen from the middle of the disc.
    pub title_y: f64,
    /// The middle of each cell, seen from there too.
    pub places: Vec<Point>,
}

impl DiscRows {
    pub fn new(cells: usize, cell: Size, title: Size, padding: f64) -> Self {
        let mut inner = (title.width / 2.0).max(cell.width.min(cell.height) / 2.0);
        loop {
            if let Some(rows) = rows(cells, cell, title, inner) {
                return Self::placed(&rows, inner + padding, cell, title);
            }
            inner += 1.0;
        }
    }

    fn placed(rows: &[usize], radius: f64, cell: Size, title: Size) -> Self {
        let top = -(title.height + rows.len() as f64 * cell.height) / 2.0;
        let place = |row: usize, column: usize| {
            let middle = (rows[row] as f64 - 1.0) / 2.0;
            Point::new(
                (column as f64 - middle) * cell.width,
                top + title.height + (row as f64 + 0.5) * cell.height,
            )
        };
        let places = rows.iter().enumerate();
        Self {
            radius,
            title_y: top + title.height / 2.0,
            places: places
                .flat_map(|(row, &count)| (0..count).map(move |column| place(row, column)))
                .collect(),
        }
    }
}

/// How many cells each row gets, or nothing if a disc of this size is too small.
fn rows(cells: usize, cell: Size, title: Size, inner: f64) -> Option<Vec<usize>> {
    let mut best: Option<(usize, Vec<usize>)> = None;
    for count in 0..=cells.max(1) {
        let top = -(title.height + count as f64 * cell.height) / 2.0;
        let title_fits = title.width == 0.0 || width(top, inner) >= title.width;
        if top <= -inner || !title_fits {
            break;
        }
        let in_row = |row: usize| {
            let start = top + title.height + row as f64 * cell.height;
            // The corners of a cell are empty.
            let edges = [0.12, 0.88].map(|part| (start + cell.height * part).abs());
            let far = edges[0].max(edges[1]);
            if far < inner {
                ((width(far, inner) + cell.width * 0.2) / cell.width) as usize
            } else {
                0
            }
        };
        let rows: Vec<usize> = (0..count).map(in_row).collect();
        let total = rows.iter().sum();
        let is_better = best.as_ref().is_none_or(|(most, _)| total > *most);
        if total >= cells && !rows.contains(&0) && is_better {
            best = Some((total, rows));
        }
    }
    best.map(|(_, rows)| shortened(rows, cells))
}

/// How wide a disc is at this height.
fn width(y: f64, inner: f64) -> f64 {
    2.0 * (inner * inner - y * y).max(0.0).sqrt()
}

/// Takes away places that nobody needs, always from the longest row.
fn shortened(mut rows: Vec<usize>, cells: usize) -> Vec<usize> {
    while rows.iter().sum::<usize>() > cells {
        let longest = rows.iter().max().copied();
        let Some(row) = rows.iter().rposition(|row| Some(*row) == longest) else {
            break;
        };
        rows[row] -= 1;
    }
    rows
}
