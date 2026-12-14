use super::Page;
use gpui::{IntoElement, PathBuilder, Pixels, Point, Rgba, Styled, canvas, point, px};

pub fn icon(page: Page, color: Rgba) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            let origin = bounds.origin;
            let mut path = PathBuilder::stroke(px(1.15));
            let p = |x: f32, y: f32| point(origin.x + px(x), origin.y + px(y));
            match page {
                Page::Collections => {
                    for (x, y) in [(2.0, 2.0), (9.0, 2.0), (2.0, 9.0), (9.0, 9.0)] {
                        rectangle(&mut path, origin, x, y, 4.8, 4.8);
                    }
                }
                Page::Apps => {
                    rectangle(&mut path, origin, 2.0, 6.0, 12.0, 8.0);
                    line(&mut path, origin, &[(3.7, 4.0), (12.3, 4.0)]);
                    line(&mut path, origin, &[(5.0, 2.0), (11.0, 2.0)]);
                }
                Page::Activity => {
                    for (x, y) in [(2.5, 6.0), (6.2, 2.1), (10.0, 4.0), (13.7, 8.5)] {
                        line(&mut path, origin, &[(x, y), (x, 11.6)]);
                    }
                    line(&mut path, origin, &[(1.5, 14.0), (14.5, 14.0)]);
                }
                Page::General => {
                    line(
                        &mut path,
                        origin,
                        &[
                            (6.4, 1.5),
                            (9.6, 1.5),
                            (10.1, 3.8),
                            (11.3, 4.4),
                            (13.5, 3.8),
                            (15.0, 6.4),
                            (13.4, 8.0),
                            (13.4, 9.0),
                            (14.8, 10.6),
                            (13.4, 13.2),
                            (11.1, 12.7),
                            (10.1, 13.2),
                            (9.6, 15.0),
                            (6.4, 15.0),
                            (5.9, 13.2),
                            (4.9, 12.7),
                            (2.6, 13.2),
                            (1.2, 10.6),
                            (2.6, 9.0),
                            (2.6, 8.0),
                            (1.0, 6.4),
                            (2.5, 3.8),
                            (4.7, 4.4),
                            (5.9, 3.8),
                            (6.4, 1.5),
                        ],
                    );
                    path.move_to(p(10.1, 8.2));
                    path.cubic_bezier_to(p(5.9, 8.2), p(10.1, 5.3), p(5.9, 5.3));
                    path.cubic_bezier_to(p(10.1, 8.2), p(5.9, 11.1), p(10.1, 11.1));
                }
                Page::Shortcuts => {
                    rectangle(&mut path, origin, 0.9, 3.7, 14.2, 8.8);
                    for y in [6.5, 8.8] {
                        for x in [3.0, 5.4, 7.8, 10.2, 12.6] {
                            line(&mut path, origin, &[(x, y), (x + 0.8, y)]);
                        }
                    }
                    line(&mut path, origin, &[(5.6, 10.6), (10.4, 10.6)]);
                }
                Page::Links => {
                    path.move_to(p(7.5, 5.2));
                    line_to(&mut path, origin, &[(10.0, 2.7)]);
                    path.cubic_bezier_to(p(13.9, 6.4), p(12.6, 0.2), p(16.2, 4.2));
                    line_to(&mut path, origin, &[(10.7, 9.7)]);
                    path.cubic_bezier_to(p(7.1, 9.8), p(9.7, 10.7), p(8.2, 10.7));
                    path.move_to(p(8.5, 10.8));
                    line_to(&mut path, origin, &[(6.0, 13.3)]);
                    path.cubic_bezier_to(p(2.1, 9.6), p(3.4, 15.8), p(-0.2, 11.8));
                    line_to(&mut path, origin, &[(5.3, 6.3)]);
                    path.cubic_bezier_to(p(8.9, 6.2), p(6.3, 5.3), p(7.8, 5.3));
                }
                Page::Diagnostics => {
                    line(
                        &mut path,
                        origin,
                        &[
                            (3.5, 2.1),
                            (6.0, 4.7),
                            (5.3, 6.1),
                            (4.1, 6.8),
                            (1.7, 4.3),
                            (2.1, 6.9),
                            (4.4, 8.0),
                            (6.1, 7.9),
                            (12.3, 14.4),
                            (14.3, 12.5),
                            (7.7, 6.1),
                            (7.9, 4.2),
                            (6.4, 2.2),
                            (3.5, 2.1),
                        ],
                    );
                    line(
                        &mut path,
                        origin,
                        &[(7.1, 9.6), (2.0, 14.2), (1.1, 13.1), (5.9, 8.2)],
                    );
                    line(
                        &mut path,
                        origin,
                        &[
                            (9.3, 6.8),
                            (12.2, 4.0),
                            (12.5, 2.8),
                            (14.4, 1.8),
                            (15.1, 2.6),
                            (14.1, 4.6),
                            (13.0, 4.9),
                            (10.3, 7.8),
                        ],
                    );
                }
            }
            if let Ok(path) = path.build() {
                window.paint_path(path, color);
            }
        },
    )
    .size(px(15.0))
    .flex_shrink_0()
}

fn rectangle(path: &mut PathBuilder, origin: Point<Pixels>, x: f32, y: f32, w: f32, h: f32) {
    line(
        path,
        origin,
        &[(x, y), (x + w, y), (x + w, y + h), (x, y + h)],
    );
    path.close();
}

fn line(path: &mut PathBuilder, origin: Point<Pixels>, points: &[(f32, f32)]) {
    if let Some(((x, y), rest)) = points.split_first() {
        path.move_to(point(origin.x + px(*x), origin.y + px(*y)));
        line_to(path, origin, rest);
    }
}

fn line_to(path: &mut PathBuilder, origin: Point<Pixels>, points: &[(f32, f32)]) {
    for &(x, y) in points {
        path.line_to(point(origin.x + px(x), origin.y + px(y)));
    }
}
