//! A box that floats above the page, with an arrow to what it belongs to.
use super::lively::{Cover, Id, Mark, mark};
use super::widgets::column;
use crate::style::{Palette, shadow};
use gpui::{
    Bounds, Div, IntoElement, PathBuilder, Pixels, Window, canvas, div, point, prelude::*, px,
};

const CORNER: f32 = 14.0;
/// The arrow.
const TIP: (f32, f32) = (26.0, 12.0);
/// Space to the edge of the window.
const EDGE: f32 = 8.0;
/// Something always stays visible, even if there is no space.
const LEAST_HEIGHT: f32 = 160.0;
/// How far a box glides when it appears.
const GLIDE: f32 = 8.0;

/// Where a box is.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Place {
    left: f32,
    top: f32,
    width: f32,
    /// Less than wanted if the window is too small.
    pub height: f32,
    is_above: bool,
    /// Where the arrow points, from the left edge of the box.
    middle: f32,
}

/// The place for a box of this size, below its target if there is enough space.
pub fn place(target: Bounds<Pixels>, (width, height): (f32, f32), window: &Window) -> Place {
    let size = window.viewport_size();
    place_in(
        target,
        (width, height),
        (f32::from(size.width), f32::from(size.height)),
    )
}

fn place_in(target: Bounds<Pixels>, (width, height): (f32, f32), window: (f32, f32)) -> Place {
    let center = f32::from(target.center().x);
    let left = (center - width / 2.0)
        .min(window.0 - width - EDGE)
        .max(EDGE);
    let above = f32::from(target.top()) - TIP.1 - EDGE;
    let below = window.1 - f32::from(target.bottom()) - TIP.1 - EDGE;
    let is_above = below < height && above > below;
    let (top, height) = if is_above {
        let height = above.min(height);
        (EDGE + above - height, height)
    } else {
        let least = LEAST_HEIGHT.min(height);
        (
            f32::from(target.bottom()) + TIP.1,
            below.clamp(least, height),
        )
    };
    let edge = CORNER + TIP.0 / 2.0;
    Place {
        left,
        top,
        width,
        height,
        is_above,
        middle: (center - left).clamp(edge, width - edge),
    }
}

/// Puts a box in its place, where it glides in from its target.
pub fn float(name: &'static str, place: Place, panel: impl IntoElement) -> Div {
    let arriving = Mark::Arriving {
        id: Id::new(name),
        from: if place.is_above { GLIDE } else { -GLIDE },
    };
    div()
        .absolute()
        .left(px(place.left))
        .top(px(place.top))
        .w(px(place.width))
        // The arrow belongs to it.
        .child(mark(Mark::Cover(Cover::Solid)).inset(px(-TIP.1)))
        .child(mark(arriving).inset(px(-TIP.1)))
        .child(panel)
}

/// The empty box.
pub fn panel(place: Place, p: Palette) -> Div {
    column()
        .relative()
        .w_full()
        .rounded(px(CORNER))
        .bg(p.menu)
        .shadow(vec![shadow(8.0, 24.0), shadow(0.0, 1.5)])
        .occlude()
        .child(tip(place, p))
}

/// The arrow, drawn over the edge of the box.
fn tip(place: Place, p: Palette) -> impl IntoElement {
    let (width, height) = TIP;
    let is_above = place.is_above;
    let drawing = canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            // Up and down are the other way round if the box is above its target.
            let at = |x: f32, y: f32| {
                let y = if is_above { height - y } else { y };
                bounds.origin + point(px(x), px(y))
            };
            let half = width / 2.0;
            let mut path = PathBuilder::fill();
            path.move_to(at(0.0, height));
            path.cubic_bezier_to(at(half - 1.5, 1.0), at(6.0, height), at(half - 5.0, 2.8));
            path.cubic_bezier_to(
                at(half + 1.5, 1.0),
                at(half - 0.8, 0.3),
                at(half + 0.8, 0.3),
            );
            path.cubic_bezier_to(
                at(width, height),
                at(half + 5.0, 2.8),
                at(width - 6.0, height),
            );
            path.close();
            if let Ok(path) = path.build() {
                window.paint_path(path, p.menu);
            }
        },
    );
    let drawing = drawing
        .absolute()
        .left(px(place.middle - width / 2.0))
        .w(px(width))
        .h(px(height));
    if is_above {
        drawing.bottom(px(-height))
    } else {
        drawing.top(px(-height))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::size;

    #[test]
    fn a_box_stays_inside_the_window() {
        const BOX: (f32, f32) = (320.0, 380.0);
        const WINDOW: (f32, f32) = (980.0, 740.0);
        let target = |x: f32, y: f32| Bounds::new(point(px(x), px(y)), size(px(76.0), px(78.0)));
        let found = |place: Place| (place.left, place.top, place.height, place.is_above);
        // Below its target, with its arrow in the middle.
        let place = place_in(target(400.0, 100.0), BOX, WINDOW);
        assert_eq!(found(place), (278.0, 190.0, 380.0, false));
        assert_eq!(place.middle, 160.0);
        // At the right edge, and above a target at the bottom.
        let place = place_in(target(900.0, 600.0), BOX, WINDOW);
        assert_eq!(found(place), (652.0, 208.0, 380.0, true));
        assert!(place.middle > 260.0);
        // There is not enough space on any side of it.
        let place = place_in(target(400.0, 220.0), BOX, (840.0, 560.0));
        assert_eq!(found(place), (278.0, 310.0, 242.0, false));
        // A small box does not grow.
        let place = place_in(target(400.0, 100.0), (320.0, 90.0), WINDOW);
        assert_eq!(place.height, 90.0);
    }
}
