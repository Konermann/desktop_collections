//! Small drawings for buttons and pages, in the style of the symbols of macOS. They have the color of
//! the text around them.
use super::Page;
use gpui::{
    IntoElement, LineCap, LineJoin, PathBuilder, PathStyle, Pixels, Point, Rgba, StrokeOptions,
    Styled, canvas, point, px, rgb,
};
use std::f32::consts::TAU;

#[derive(Clone, Copy, PartialEq, Eq)]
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

/// Draws on a grid of 16 by 16 points.
struct Pen {
    lines: PathBuilder,
    dots: PathBuilder,
    origin: Point<Pixels>,
    scale: f32,
}

type Place = (f32, f32);

impl Pen {
    fn at(&self, (x, y): Place) -> Point<Pixels> {
        point(
            self.origin.x + px(x * self.scale),
            self.origin.y + px(y * self.scale),
        )
    }

    fn line(&mut self, points: &[Place]) {
        if let Some((first, rest)) = points.split_first() {
            let first = self.at(*first);
            self.lines.move_to(first);
            for next in rest {
                let next = self.at(*next);
                self.lines.line_to(next);
            }
        }
    }

    fn shape(&mut self, points: &[Place]) {
        self.line(points);
        self.lines.close();
    }

    /// Goes on from the last point. Every curve has its end and two points that pull it.
    fn curves(&mut self, curves: &[(Place, Place, Place)]) {
        for &(to, first, second) in curves {
            let (to, first, second) = (self.at(to), self.at(first), self.at(second));
            self.lines.cubic_bezier_to(to, first, second);
        }
    }

    /// Goes from one point to the other, clockwise on a circle.
    fn arc(&mut self, from: Place, to: Place, radius: f32, large: bool) {
        let (from, to) = (self.at(from), self.at(to));
        let radius = px(radius * self.scale);
        self.lines.move_to(from);
        self.lines
            .arc_to(point(radius, radius), px(0.0), large, true, to);
    }

    fn circle(&mut self, middle: Place, radius: f32) {
        let (from, to, radius) = self.half_circle(middle, radius);
        circle(&mut self.lines, from, to, radius);
    }

    fn dot(&mut self, middle: Place, radius: f32) {
        let (from, to, radius) = self.half_circle(middle, radius);
        circle(&mut self.dots, from, to, radius);
    }

    fn half_circle(&self, (x, y): Place, radius: f32) -> (Point<Pixels>, Point<Pixels>, Pixels) {
        let (left, right) = ((x - radius, y), (x + radius, y));
        (self.at(left), self.at(right), px(radius * self.scale))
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
        let start = self.at((x + radius, y));
        let round = px(radius * self.scale);
        self.lines.move_to(start);
        for (from, to) in corners {
            let (from, to) = (self.at(from), self.at(to));
            self.lines.line_to(from);
            self.lines
                .arc_to(point(round, round), px(0.0), false, true, to);
        }
        self.lines.close();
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
                let end = self.at((10.7, 9.7));
                self.lines.line_to(end);
                self.curves(&[((7.1, 9.8), (9.7, 10.7), (8.2, 10.7))]);
                self.line(&[(8.5, 10.8), (6.0, 13.3)]);
                self.curves(&[((2.1, 9.6), (3.4, 15.8), (-0.2, 11.8))]);
                let end = self.at((5.3, 6.3));
                self.lines.line_to(end);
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
                let end = self.at((6.6, 2.0));
                self.lines.line_to(end);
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
                self.lines.close();
                self.circle((8.0, 8.0), 2.1);
            }
            Symbol::CrossedEye => {
                self.draw(Symbol::Eye);
                self.line(&[(3.0, 2.4), (13.0, 13.6)]);
            }
        }
    }
}

fn circle(path: &mut PathBuilder, from: Point<Pixels>, to: Point<Pixels>, radius: Pixels) {
    path.move_to(from);
    for end in [to, from] {
        path.arc_to(point(radius, radius), px(0.0), false, true, end);
    }
    path.close();
}

fn stroke(width: f32) -> PathBuilder {
    PathBuilder::default().with_style(PathStyle::Stroke(StrokeOptions {
        line_width: width,
        line_cap: LineCap::Round,
        line_join: LineJoin::Round,
        ..StrokeOptions::default()
    }))
}

pub fn symbol(symbol: Symbol, size: f32) -> impl IntoElement {
    let width = match symbol {
        Symbol::Check | Symbol::Choose | Symbol::Close => 1.5,
        Symbol::Page(_) => 1.1,
        _ => 1.2,
    };
    canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            let mut pen = Pen {
                lines: stroke(width),
                dots: PathBuilder::fill(),
                origin: bounds.origin,
                scale: size / 16.0,
            };
            pen.draw(symbol);
            for path in [pen.lines, pen.dots] {
                if let Ok(path) = path.build() {
                    window.paint_path(path, window.text_style().color);
                }
            }
        },
    )
    .size(px(size))
    .flex_shrink_0()
}

const CHECK: &[&[Place]] = &[&[(4.9, 8.4), (7.1, 10.7), (11.0, 5.4)]];
const CROSS: &[&[Place]] = &[&[(5.4, 5.4), (10.6, 10.6)], &[(10.6, 5.4), (5.4, 10.6)]];

/// A colored circle with a check mark.
pub fn done(color: Rgba, size: f32) -> impl IntoElement {
    badge(color, rgb(0xffffff), CHECK, size)
}

/// The same for something that stays. `behind` is the color around it, which shines through the mark.
pub fn kept(color: Rgba, behind: Rgba, size: f32) -> impl IntoElement {
    badge(color, behind, CHECK, size)
}

/// A colored circle with a cross, for something that goes.
pub fn gone(color: Rgba, behind: Rgba, size: f32) -> impl IntoElement {
    badge(color, behind, CROSS, size)
}

fn badge(
    color: Rgba,
    mark: Rgba,
    lines: &'static [&'static [Place]],
    size: f32,
) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            let mut pen = Pen {
                lines: stroke(1.4),
                dots: PathBuilder::fill(),
                origin: bounds.origin,
                scale: size / 16.0,
            };
            pen.dot((8.0, 8.0), 7.8);
            for line in lines {
                pen.line(line);
            }
            if let Ok(path) = pen.dots.build() {
                window.paint_path(path, color);
            }
            if let Ok(path) = pen.lines.build() {
                window.paint_path(path, mark);
            }
        },
    )
    .size(px(size))
    .flex_shrink_0()
}

/// A colored triangle with an exclamation mark.
pub fn problem(color: Rgba, size: f32) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            let scale = size / 16.0;
            let pen = |lines: PathBuilder| Pen {
                lines,
                dots: PathBuilder::fill(),
                origin: bounds.origin,
                scale,
            };
            let corners = [(8.0, 2.4), (14.4, 13.4), (1.6, 13.4)];
            // The wide line makes the corners round.
            for path in [PathBuilder::fill(), stroke(2.4 * scale)] {
                let mut triangle = pen(path);
                triangle.shape(&corners);
                if let Ok(path) = triangle.lines.build() {
                    window.paint_path(path, color);
                }
            }
            let mut mark = pen(stroke(1.5 * scale));
            mark.line(&[(8.0, 5.7), (8.0, 9.2)]);
            mark.dot((8.0, 11.8), 0.95);
            for path in [mark.lines, mark.dots] {
                if let Ok(path) = path.build() {
                    window.paint_path(path, rgb(0xffffff));
                }
            }
        },
    )
    .size(px(size))
    .flex_shrink_0()
}
