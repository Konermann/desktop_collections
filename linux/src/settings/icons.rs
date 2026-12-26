//! Small drawings for buttons and pages. They have the color of the text around them.
use super::Page;
use gpui::{IntoElement, PathBuilder, Pixels, Point, Styled, canvas, point, px};

#[derive(Clone, Copy)]
pub enum Symbol {
    Page(Page),
    Plus,
    Dots,
    Pencil,
    Close,
    Reset,
    Choose,
    Check,
    Search,
    Power,
}

/// Draws on a grid of 16 by 16 points.
struct Pen {
    path: PathBuilder,
    origin: Point<Pixels>,
    scale: f32,
}

impl Pen {
    fn at(&self, (x, y): (f32, f32)) -> Point<Pixels> {
        point(
            self.origin.x + px(x * self.scale),
            self.origin.y + px(y * self.scale),
        )
    }

    fn line(&mut self, points: &[(f32, f32)]) {
        if let Some((first, rest)) = points.split_first() {
            let first = self.at(*first);
            self.path.move_to(first);
            for next in rest {
                let next = self.at(*next);
                self.path.line_to(next);
            }
        }
    }

    fn shape(&mut self, points: &[(f32, f32)]) {
        self.line(points);
        self.path.close();
    }

    /// Goes from one point to the other, clockwise on a circle.
    fn arc(&mut self, from: (f32, f32), to: (f32, f32), radius: f32, large: bool) {
        let (from, to) = (self.at(from), self.at(to));
        let radius = px(radius * self.scale);
        self.path.move_to(from);
        self.path
            .arc_to(point(radius, radius), px(0.0), large, true, to);
    }

    fn circle(&mut self, (x, y): (f32, f32), radius: f32) {
        let (left, right) = ((x - radius, y), (x + radius, y));
        self.arc(left, right, radius, false);
        let left = self.at(left);
        let radius = px(radius * self.scale);
        self.path
            .arc_to(point(radius, radius), px(0.0), false, true, left);
        self.path.close();
    }

    /// A rectangle with round corners.
    fn plate(&mut self, x: f32, y: f32, width: f32, height: f32) {
        let radius = 1.1;
        let (right, bottom) = (x + width, y + height);
        let corners = [
            ((right - radius, y), (right, y + radius)),
            ((right, bottom - radius), (right - radius, bottom)),
            ((x + radius, bottom), (x, bottom - radius)),
            ((x, y + radius), (x + radius, y)),
        ];
        let start = self.at((x + radius, y));
        let round = px(radius * self.scale);
        self.path.move_to(start);
        for (from, to) in corners {
            let (from, to) = (self.at(from), self.at(to));
            self.path.line_to(from);
            self.path
                .arc_to(point(round, round), px(0.0), false, true, to);
        }
        self.path.close();
    }

    fn page(&mut self, page: Page) {
        match page {
            Page::Collections => {
                self.plate(1.6, 6.4, 12.8, 7.6);
                self.line(&[(3.4, 4.1), (12.6, 4.1)]);
                self.line(&[(5.0, 1.9), (11.0, 1.9)]);
            }
            Page::Switcher => {
                for (x, y) in [(1.9, 1.9), (9.1, 1.9), (1.9, 9.1), (9.1, 9.1)] {
                    self.plate(x, y, 5.0, 5.0);
                }
            }
            Page::Shortcuts => {
                self.plate(0.9, 3.4, 14.2, 9.2);
                for y in [6.1, 8.4] {
                    for x in [3.1, 5.5, 7.9, 10.3, 12.5] {
                        self.line(&[(x, y), (x + 0.8, y)]);
                    }
                }
                self.line(&[(5.4, 10.6), (10.6, 10.6)]);
            }
            Page::Links => {
                let curve = |pen: &mut Self, to, first, second| {
                    let (to, first, second) = (pen.at(to), pen.at(first), pen.at(second));
                    pen.path.cubic_bezier_to(to, first, second);
                };
                self.line(&[(7.5, 5.2), (10.0, 2.7)]);
                curve(self, (13.9, 6.4), (12.6, 0.2), (16.2, 4.2));
                let end = self.at((10.7, 9.7));
                self.path.line_to(end);
                curve(self, (7.1, 9.8), (9.7, 10.7), (8.2, 10.7));
                self.line(&[(8.5, 10.8), (6.0, 13.3)]);
                curve(self, (2.1, 9.6), (3.4, 15.8), (-0.2, 11.8));
                let end = self.at((5.3, 6.3));
                self.path.line_to(end);
                curve(self, (8.9, 6.2), (6.3, 5.3), (7.8, 5.3));
            }
            Page::General => {
                self.line(&[(1.6, 4.6), (7.6, 4.6)]);
                self.line(&[(11.6, 4.6), (14.4, 4.6)]);
                self.circle((9.6, 4.6), 1.9);
                self.line(&[(1.6, 11.4), (4.4, 11.4)]);
                self.line(&[(8.4, 11.4), (14.4, 11.4)]);
                self.circle((6.4, 11.4), 1.9);
            }
            Page::Activity => {
                for (x, y) in [(3.0, 8.4), (6.4, 4.2), (9.8, 6.4), (13.2, 2.2)] {
                    self.line(&[(x, y), (x, 11.6)]);
                }
                self.line(&[(1.6, 14.0), (14.4, 14.0)]);
            }
            Page::Diagnostics => {
                self.line(&[
                    (1.2, 8.4),
                    (4.4, 8.4),
                    (6.4, 3.0),
                    (9.4, 13.2),
                    (11.4, 8.4),
                    (14.8, 8.4),
                ]);
            }
        }
    }
}

pub fn symbol(symbol: Symbol, size: f32) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            let scale = size / 16.0;
            let mut pen = Pen {
                path: match symbol {
                    Symbol::Dots => PathBuilder::fill(),
                    _ => PathBuilder::stroke(px(1.3 * scale.max(0.9))),
                },
                origin: bounds.origin,
                scale,
            };
            match symbol {
                Symbol::Page(page) => pen.page(page),
                Symbol::Plus => {
                    pen.line(&[(8.0, 2.8), (8.0, 13.2)]);
                    pen.line(&[(2.8, 8.0), (13.2, 8.0)]);
                }
                Symbol::Dots => {
                    for x in [3.2, 8.0, 12.8] {
                        pen.circle((x, 8.0), 1.35);
                    }
                }
                Symbol::Pencil => {
                    pen.shape(&[
                        (2.7, 13.3),
                        (3.4, 10.3),
                        (10.7, 3.0),
                        (13.0, 5.3),
                        (5.7, 12.6),
                    ]);
                    pen.line(&[(9.0, 4.7), (11.3, 7.0)]);
                }
                Symbol::Close => {
                    pen.line(&[(4.2, 4.2), (11.8, 11.8)]);
                    pen.line(&[(11.8, 4.2), (4.2, 11.8)]);
                }
                Symbol::Reset => {
                    pen.arc((3.4, 6.2), (3.8, 11.0), 5.1, true);
                    pen.line(&[(3.0, 2.7), (3.0, 6.4), (6.7, 6.4)]);
                }
                Symbol::Choose => {
                    pen.line(&[(5.2, 6.3), (8.0, 3.5), (10.8, 6.3)]);
                    pen.line(&[(5.2, 9.7), (8.0, 12.5), (10.8, 9.7)]);
                }
                Symbol::Check => pen.line(&[(3.2, 8.4), (6.5, 11.7), (12.8, 4.6)]),
                Symbol::Search => {
                    pen.circle((6.9, 6.9), 4.3);
                    pen.line(&[(10.1, 10.1), (13.6, 13.6)]);
                }
                Symbol::Power => {
                    pen.arc((11.4, 4.6), (4.6, 4.6), 5.4, true);
                    pen.line(&[(8.0, 1.8), (8.0, 7.4)]);
                }
            }
            if let Ok(path) = pen.path.build() {
                window.paint_path(path, window.text_style().color);
            }
        },
    )
    .size(px(size))
    .flex_shrink_0()
}
