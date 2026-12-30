//! Small drawings for buttons and pages, in the style of the symbols of macOS. They have the color of
//! the text around them. GPUI draws each one only once and keeps the picture.
use super::Page;
use gpui::{IntoElement, Rgba, SharedString, Styled, TransformationMatrix, canvas, px, rgb};
use std::cell::RefCell;
use std::collections::HashMap;
use std::f32::consts::TAU;
use std::fmt::Write;
use std::rc::Rc;

/// Space for the lines around the picture, in points.
const EDGE: f32 = 2.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Symbol {
    Page(Page),
    Plus,
    /// In a circle, for a menu with more to do.
    More,
    /// In a circle, to take something out.
    Remove,
    /// In a circle, to add something.
    Add,
    Pencil,
    Trash,
    Reset,
    Close,
    Choose,
    Check,
    Eye,
    CrossedEye,
}

/// Draws on a grid of 16 by 16 points, as the path of an SVG.
#[derive(Default)]
struct Pen {
    lines: String,
    dots: String,
}

type Place = (f32, f32);

impl Pen {
    fn line(&mut self, points: &[Place]) {
        for (index, (x, y)) in points.iter().enumerate() {
            let step = if index == 0 { 'M' } else { 'L' };
            let _ = write!(self.lines, "{step}{x} {y}");
        }
    }

    fn shape(&mut self, points: &[Place]) {
        self.line(points);
        self.close();
    }

    /// Goes back to where the line has started.
    fn close(&mut self) {
        self.lines.push('Z');
    }

    /// Goes on from the last point.
    fn line_to(&mut self, (x, y): Place) {
        let _ = write!(self.lines, "L{x} {y}");
    }

    /// Goes on from the last point. Every curve has its end and two points that pull it.
    fn curves(&mut self, curves: &[(Place, Place, Place)]) {
        for ((x, y), first, second) in curves {
            let (first, second) = (
                format!("{} {}", first.0, first.1),
                format!("{} {}", second.0, second.1),
            );
            let _ = write!(self.lines, "C{first} {second} {x} {y}");
        }
    }

    /// Goes from one point to the other, clockwise on a circle.
    fn arc(&mut self, from: Place, to: Place, radius: f32, large: bool) {
        self.line(&[from]);
        self.arc_to(to, radius, large);
    }

    fn arc_to(&mut self, (x, y): Place, radius: f32, large: bool) {
        let large = u8::from(large);
        let _ = write!(self.lines, "A{radius} {radius} 0 {large} 1 {x} {y}");
    }

    fn circle(&mut self, middle: Place, radius: f32) {
        self.lines.push_str(&circle(middle, radius));
    }

    fn dot(&mut self, middle: Place, radius: f32) {
        self.dots.push_str(&circle(middle, radius));
    }

    /// A rectangle with round corners.
    fn plate(&mut self, (x, y): Place, (width, height): Place, radius: f32) {
        let (right, bottom) = (x + width, y + height);
        let corners = [
            ((right - radius, y), (right, y + radius)),
            ((right, bottom - radius), (right - radius, bottom)),
            ((x + radius, bottom), (x, bottom - radius)),
            ((x, y + radius), (x + radius, y)),
        ];
        self.line(&[(x + radius, y)]);
        for (from, to) in corners {
            self.line_to(from);
            self.arc_to(to, radius, false);
        }
        self.close();
    }

    fn page(&mut self, page: Page) {
        match page {
            Page::Collections => {
                for x in [3.0, 8.0, 13.0] {
                    self.circle((x, 8.0), 1.75);
                }
                for x in [5.5, 10.5] {
                    self.circle((x, 3.6), 1.75);
                    self.circle((x, 12.4), 1.75);
                }
            }
            Page::Switcher => {
                for x in [2.6, 9.1] {
                    for y in [2.6, 9.1] {
                        self.plate((x, y), (4.3, 4.3), 1.0);
                    }
                }
            }
            Page::Desktops => {
                self.plate((0.9, 1.8), (14.2, 9.6), 1.5);
                self.line(&[(6.7, 11.4), (6.5, 14.0)]);
                self.line(&[(9.3, 11.4), (9.5, 14.0)]);
                self.line(&[(5.6, 14.1), (10.4, 14.1)]);
            }
            Page::Shortcuts => {
                self.plate((0.6, 3.6), (14.8, 8.9), 1.6);
                for y in [6.0, 8.0] {
                    for column in 0..6 {
                        self.dot((2.9 + column as f32 * 2.04, y), 0.55);
                    }
                }
                self.dot((2.9, 10.0), 0.55);
                self.line(&[(5.2, 10.0), (10.8, 10.0)]);
                self.dot((13.1, 10.0), 0.55);
            }
            Page::Links => {
                self.line(&[(7.5, 5.2), (10.0, 2.7)]);
                self.curves(&[((13.9, 6.4), (12.6, 0.2), (16.2, 4.2))]);
                self.line_to((10.7, 9.7));
                self.curves(&[((7.1, 9.8), (9.7, 10.7), (8.2, 10.7))]);
                self.line(&[(8.5, 10.8), (6.0, 13.3)]);
                self.curves(&[((2.1, 9.6), (3.4, 15.8), (-0.2, 11.8))]);
                self.line_to((5.3, 6.3));
                self.curves(&[((8.9, 6.2), (6.3, 5.3), (7.8, 5.3))]);
            }
            Page::General => {
                // A gear with 8 round teeth.
                let points: Vec<Place> = (0..128)
                    .map(|step| step as f32 * TAU / 128.0)
                    .map(|angle| {
                        let tooth = libm::tanhf(2.6 * (8.0 * angle).cos());
                        let radius = 5.5 + 0.72 * tooth;
                        (8.0 + radius * angle.sin(), 8.0 - radius * angle.cos())
                    })
                    .collect();
                self.shape(&points);
                self.circle((8.0, 8.0), 1.8);
            }
            Page::Activity => {
                for (x, y) in [(0.6, 6.4), (6.2, 4.5), (11.8, 2.6)] {
                    self.plate((x, y), (3.6, 13.4 - y), 0.9);
                }
            }
            Page::Diagnostics => {
                self.line(&[(2.9, 2.0), (2.0, 2.0)]);
                self.curves(&[
                    ((0.6, 3.6), (1.1, 2.0), (0.6, 2.6)),
                    ((4.75, 9.6), (0.6, 6.8), (2.9, 9.6)),
                    ((8.9, 3.6), (6.6, 9.6), (8.9, 6.8)),
                    ((7.5, 2.0), (8.9, 2.6), (8.4, 2.0)),
                ]);
                self.line_to((6.6, 2.0));
                self.line(&[(4.75, 9.6)]);
                self.curves(&[
                    ((7.2, 14.2), (4.75, 12.4), (5.4, 14.2)),
                    ((10.3, 9.4), (9.6, 14.2), (9.8, 12.0)),
                    ((12.6, 6.5), (10.6, 7.6), (11.4, 6.5)),
                    ((15.0, 10.5), (14.2, 6.5), (15.0, 8.2)),
                ]);
                self.circle((15.0, 12.0), 1.4);
                self.dot((3.1, 2.0), 0.8);
                self.dot((6.4, 2.0), 0.8);
            }
        }
    }

    fn draw(&mut self, symbol: Symbol) {
        match symbol {
            Symbol::Page(page) => self.page(page),
            Symbol::Plus => {
                self.line(&[(8.0, 1.8), (8.0, 14.2)]);
                self.line(&[(1.8, 8.0), (14.2, 8.0)]);
            }
            Symbol::More => {
                self.circle((8.0, 8.0), 7.2);
                for x in [4.7, 8.0, 11.3] {
                    self.dot((x, 8.0), 0.95);
                }
            }
            Symbol::Remove => {
                self.circle((8.0, 8.0), 7.2);
                self.line(&[(5.5, 5.5), (10.5, 10.5)]);
                self.line(&[(10.5, 5.5), (5.5, 10.5)]);
            }
            Symbol::Add => {
                self.circle((8.0, 8.0), 7.2);
                self.line(&[(8.0, 4.6), (8.0, 11.4)]);
                self.line(&[(4.6, 8.0), (11.4, 8.0)]);
            }
            Symbol::Pencil => {
                self.shape(&[
                    (2.1, 13.9),
                    (2.8, 11.4),
                    (12.2, 2.0),
                    (14.0, 3.8),
                    (4.6, 13.2),
                ]);
                self.line(&[(10.7, 3.5), (12.5, 5.3)]);
            }
            Symbol::Trash => {
                self.line(&[(2.4, 4.1), (13.6, 4.1)]);
                self.line(&[(6.0, 4.1), (6.0, 2.2), (10.0, 2.2), (10.0, 4.1)]);
                self.line(&[(3.9, 4.1), (4.6, 14.0), (11.4, 14.0), (12.1, 4.1)]);
                self.line(&[(6.5, 6.8), (6.7, 11.4)]);
                self.line(&[(9.5, 6.8), (9.3, 11.4)]);
            }
            Symbol::Reset => {
                self.arc((3.6, 4.0), (2.3, 8.6), 6.0, true);
                self.line(&[(3.4, 0.9), (3.4, 4.4), (6.9, 4.4)]);
            }
            Symbol::Choose => {
                self.line(&[(4.6, 6.0), (8.0, 2.6), (11.4, 6.0)]);
                self.line(&[(4.6, 10.0), (8.0, 13.4), (11.4, 10.0)]);
            }
            Symbol::Close => {
                self.line(&[(3.6, 3.6), (12.4, 12.4)]);
                self.line(&[(12.4, 3.6), (3.6, 12.4)]);
            }
            Symbol::Check => self.line(&[(3.2, 8.6), (6.6, 12.0), (12.8, 3.8)]),
            Symbol::Eye => {
                self.line(&[(0.9, 8.0)]);
                self.curves(&[
                    ((15.1, 8.0), (4.4, 2.1), (11.6, 2.1)),
                    ((0.9, 8.0), (11.6, 13.9), (4.4, 13.9)),
                ]);
                self.close();
                self.circle((8.0, 8.0), 2.1);
            }
            Symbol::CrossedEye => {
                self.draw(Symbol::Eye);
                self.line(&[(3.0, 2.4), (13.0, 13.6)]);
            }
        }
    }
}

fn circle((x, y): Place, radius: f32) -> String {
    let (left, right) = (x - radius, x + radius);
    let half = format!("A{radius} {radius} 0 0 1");
    format!("M{left} {y}{half} {right} {y}{half} {left} {y}Z")
}

/// Everything in an icon that has the same color.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
enum Part {
    Symbol(Symbol),
    Circle,
    CheckMark,
    Cross,
    Triangle,
    ExclamationMark,
}

/// The name under which GPUI keeps the picture, and what it draws.
struct Drawing {
    name: SharedString,
    svg: String,
}

thread_local! {
    /// Each part in every size that was needed so far.
    static DRAWINGS: RefCell<HashMap<(Part, u32), Rc<Drawing>>> = RefCell::default();
}

impl Part {
    fn drawing(self, size: f32) -> Rc<Drawing> {
        let new = || {
            Rc::new(Drawing {
                name: format!("{self:?}-{size}").into(),
                svg: self.svg(size),
            })
        };
        DRAWINGS.with_borrow_mut(|known| {
            let known = known.entry((self, size.to_bits()));
            known.or_insert_with(new).clone()
        })
    }

    fn svg(self, size: f32) -> String {
        let mut pen = Pen::default();
        // How many units of the grid a point is.
        let point = 16.0 / size;
        // Most lines have the same width in every size.
        let width = match self {
            Self::Symbol(Symbol::Check | Symbol::Choose | Symbol::Close) => 1.5 * point,
            Self::Symbol(Symbol::Page(_)) => 1.1 * point,
            Self::Symbol(_) => 1.2 * point,
            Self::CheckMark | Self::Cross => 1.4 * point,
            Self::Circle | Self::ExclamationMark => 1.5,
            Self::Triangle => 2.4,
        };
        match self {
            Self::Symbol(symbol) => pen.draw(symbol),
            Self::Circle => pen.dot((8.0, 8.0), 7.8),
            Self::CheckMark => pen.line(&[(4.9, 8.4), (7.1, 10.7), (11.0, 5.4)]),
            Self::Cross => {
                pen.line(&[(5.4, 5.4), (10.6, 10.6)]);
                pen.line(&[(10.6, 5.4), (5.4, 10.6)]);
            }
            Self::Triangle => {
                // The wide line makes the corners round.
                pen.shape(&[(8.0, 2.4), (14.4, 13.4), (1.6, 13.4)]);
                pen.dots.clone_from(&pen.lines);
            }
            Self::ExclamationMark => {
                pen.line(&[(8.0, 5.7), (8.0, 9.2)]);
                pen.dot((8.0, 11.8), 0.95);
            }
        }
        let (start, length) = (-EDGE * point, 16.0 + 2.0 * EDGE * point);
        let Pen { lines, dots } = pen;
        format!(
            "<svg xmlns='http://www.w3.org/2000/svg' viewBox='{start} {start} {length} {length}'>\
             <path d='{lines}' fill='none' stroke='#000' stroke-width='{width}' \
             stroke-linecap='round' stroke-linejoin='round'/><path d='{dots}'/></svg>"
        )
    }
}

/// Parts above each other, from the lowest on. Without a color, a part has the one of the text around it.
fn icon<const COUNT: usize>(parts: [(Part, Option<Rgba>); COUNT], size: f32) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |area, (), window, cx| {
            for (part, color) in parts {
                let color = color.map_or_else(|| window.text_style().color, Into::into);
                let drawing = part.drawing(size);
                let _ = window.paint_svg(
                    area.dilate(px(EDGE)),
                    drawing.name.clone(),
                    Some(drawing.svg.as_bytes()),
                    TransformationMatrix::unit(),
                    color,
                    cx,
                );
            }
        },
    )
    .size(px(size))
    .flex_shrink_0()
}

pub fn symbol(symbol: Symbol, size: f32) -> impl IntoElement {
    icon([(Part::Symbol(symbol), None)], size)
}

/// A colored circle with a check mark.
pub fn done(color: Rgba, size: f32) -> impl IntoElement {
    kept(color, rgb(0xffffff), size)
}

/// The same for something that stays. `behind` is the color around it, which shines through the mark.
pub fn kept(color: Rgba, behind: Rgba, size: f32) -> impl IntoElement {
    let parts = [(Part::Circle, color), (Part::CheckMark, behind)];
    icon(parts.map(|(part, color)| (part, Some(color))), size)
}

/// A colored circle with a cross, for something that goes.
pub fn gone(color: Rgba, behind: Rgba, size: f32) -> impl IntoElement {
    let parts = [(Part::Circle, color), (Part::Cross, behind)];
    icon(parts.map(|(part, color)| (part, Some(color))), size)
}

/// A colored triangle with an exclamation mark.
pub fn problem(color: Rgba, size: f32) -> impl IntoElement {
    let parts = [
        (Part::Triangle, color),
        (Part::ExclamationMark, rgb(0xffffff)),
    ];
    icon(parts.map(|(part, color)| (part, Some(color))), size)
}

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::SvgRenderer;
    use std::sync::Arc;

    /// How much of the picture is covered, row by row.
    fn picture(part: Part, size: f32) -> Vec<Vec<u8>> {
        let renderer = SvgRenderer::new(Arc::new(()));
        let svg = renderer.parse_svg(part.svg(size).as_bytes()).unwrap();
        let picture = renderer.render_parsed(&svg, 4.0).unwrap();
        let width = picture.size(0).width.0 as usize;
        let (pixels, _) = picture.as_bytes(0).unwrap().as_chunks::<4>();
        let pixels: Vec<u8> = pixels.iter().map(|pixel| pixel[3]).collect();
        pixels.chunks_exact(width).map(<[u8]>::to_vec).collect()
    }

    #[test]
    fn icons_are_complete() {
        let pages = [
            Page::Collections,
            Page::Switcher,
            Page::Desktops,
            Page::Shortcuts,
            Page::Links,
            Page::General,
            Page::Activity,
            Page::Diagnostics,
        ];
        let symbols = [
            Symbol::Plus,
            Symbol::More,
            Symbol::Remove,
            Symbol::Add,
            Symbol::Pencil,
            Symbol::Trash,
            Symbol::Reset,
            Symbol::Close,
            Symbol::Choose,
            Symbol::Check,
            Symbol::Eye,
            Symbol::CrossedEye,
        ];
        let others = [
            Part::Circle,
            Part::CheckMark,
            Part::Cross,
            Part::Triangle,
            Part::ExclamationMark,
        ];
        let symbols = pages.map(Symbol::Page).into_iter().chain(symbols);
        for part in symbols.map(Part::Symbol).chain(others) {
            for size in [10.0, 16.0, 24.0] {
                let rows = picture(part, size);
                let covered = rows.iter().flatten().filter(|pixel| **pixel > 200).count();
                assert!(covered > 40, "{part:?} is empty: {covered}");
                // Nothing is cut off.
                let sides = rows.iter().flat_map(|row| [row[0], row[row.len() - 1]]);
                let mut edge = rows[0].iter().chain(&rows[rows.len() - 1]).copied();
                let is_free = edge.all(|pixel| pixel == 0) && sides.max() == Some(0);
                assert!(is_free, "{part:?} touches the edge in size {size}");
            }
        }
    }
}
