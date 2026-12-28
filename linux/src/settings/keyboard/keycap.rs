//! Paints one key of the keyboard.
use super::super::lively::lit;
use crate::overlay::text_run;
use crate::style::{MEDIUM, Palette};
use gpui::{
    App, Background, BorderStyle, Bounds, BoxShadow, Corners, Edges, PathBuilder, Pixels, Point,
    Rgba, SharedString, TextAlign, Window, fill, linear_color_stop, linear_gradient, point, px,
    quad,
};

/// How far a key goes down.
const DEPTH: f32 = 1.5;

/// How a key looks in a moment.
pub struct Keycap {
    /// From the upper left corner of the keyboard.
    pub area: Bounds<Pixels>,
    /// How much is missing at the lower left of a Return key that goes over two rows.
    pub notch: Pixels,
    pub radius: Pixels,
    pub down: f32,
    pub face: Rgba,
    pub border: Rgba,
    /// The lower edge, which makes it look like a key.
    pub below: Rgba,
    /// The colors of a lit key, from the top to the bottom.
    pub light: (Rgba, Rgba),
    pub lit: f32,

    pub label: SharedString,
    pub label_size: Pixels,
    pub line_height: Pixels,
    /// From 0 for the left side to 1 for the right one.
    pub side: f32,
    pub padding: Pixels,
    pub ink: Rgba,
}

impl Keycap {
    pub fn paint(&self, origin: Point<Pixels>, p: Palette, window: &mut Window, cx: &mut App) {
        let area = self.area + origin;
        let below = area + point(px(0.0), px(DEPTH));
        let face = area + point(px(0.0), px(DEPTH * self.down));
        let light = linear_gradient(
            180.0,
            linear_color_stop(self.light.0.alpha(self.lit), 0.0),
            linear_color_stop(self.light.1.alpha(self.lit), 1.0),
        );
        if self.notch > px(0.0) {
            self.paint_two_rows(below, face, light, p, window);
        } else {
            self.paint_one_row(below, face, light, p, window);
        }
        self.write(face, window, cx);
    }

    fn paint_one_row(
        &self,
        below: Bounds<Pixels>,
        face: Bounds<Pixels>,
        light: Background,
        p: Palette,
        window: &mut Window,
    ) {
        let bordered = |color| {
            let (line, style) = (px(1.0), BorderStyle::Solid);
            quad(face, self.radius, color, line, self.border, style)
        };
        window.paint_quad(fill(below, self.below).corner_radii(self.radius));
        if self.lit > 0.0 {
            let glow = self.light.1.alpha(0.55 * self.lit);
            let glow = BoxShadow::new(px(0.0), px(0.0), glow.into()).blur_radius(px(7.0));
            window.paint_drop_shadows(face, Corners::all(self.radius), &[glow]);
            window.paint_quad(fill(face, self.face).corner_radii(self.radius));
            window.paint_quad(bordered(light));
        } else {
            window.paint_quad(bordered(self.face.into()));
        }
        lit(Edges::all(true), self.radius.into(), p.accent, p).paint(face, window);
    }

    /// The Return key of many keyboards.
    fn paint_two_rows(
        &self,
        below: Bounds<Pixels>,
        face: Bounds<Pixels>,
        light: Background,
        p: Palette,
        window: &mut Window,
    ) {
        let mut draw = |mut path: PathBuilder, area, color: Background| {
            return_key(&mut path, area, self.notch, self.radius);
            if let Ok(path) = path.build() {
                window.paint_path(path, color);
            }
        };
        draw(PathBuilder::fill(), below, self.below.into());
        draw(PathBuilder::fill(), face, self.face.into());
        if self.lit > 0.0 {
            draw(PathBuilder::fill(), face, light);
        }
        // The line is inside, like the border of the other keys.
        let line = PathBuilder::stroke(px(1.0));
        draw(line, face.inset(px(0.5)), self.border.into());

        // The light of the pointer only knows rectangles, so the key consists of two parts for it.
        let step = face.top() + step(face.size.height);
        let left = face.left() + self.notch;
        let upper = Bounds::from_corners(face.origin, point(face.right(), step));
        let lower = Bounds::from_corners(point(left, step), face.bottom_right());
        for (area, is_upper) in [(upper, true), (lower, false)] {
            let sides = Edges {
                top: is_upper,
                bottom: !is_upper,
                left: true,
                right: true,
            };
            lit(sides, self.radius.into(), p.accent, p).paint(area, window);
        }
    }

    fn write(&self, face: Bounds<Pixels>, window: &mut Window, cx: &mut App) {
        if self.label.is_empty() {
            return;
        }
        let run = text_run(self.label.len(), MEDIUM, self.ink);
        let system = window.text_system().clone();
        let line = system.shape_line(self.label.clone(), self.label_size, &[run], None);
        let space = face.size.width - self.padding * 2.0 - line.width();
        let origin = point(
            face.left() + self.padding + space * self.side,
            face.top() + (face.size.height - self.line_height) / 2.0,
        );
        let _ = line.paint(origin, self.line_height, TextAlign::Left, None, window, cx);
    }
}

/// How high the upper part of a Return key over two rows is.
pub fn step(height: Pixels) -> Pixels {
    (height - px(4.0)) / 2.0
}

/// The outline of such a key, whose lower part is less wide.
fn return_key(path: &mut PathBuilder, area: gpui::Bounds<Pixels>, notch: Pixels, radius: Pixels) {
    let step = area.top() + step(area.size.height);
    let corners = [
        point(area.left(), area.top()),
        point(area.right(), area.top()),
        point(area.right(), area.bottom()),
        point(area.left() + notch, area.bottom()),
        point(area.left() + notch, step),
        point(area.left(), step),
    ];
    for (index, corner) in corners.iter().enumerate() {
        let before = corners[(index + corners.len() - 1) % corners.len()];
        let after = corners[(index + 1) % corners.len()];
        let from = toward(*corner, before, radius);
        if index == 0 {
            path.move_to(from);
        } else {
            path.line_to(from);
        }
        path.curve_to(toward(*corner, after, radius), *corner);
    }
    path.close();
}

/// The point at this distance on the way to another one.
fn toward(from: Point<Pixels>, to: Point<Pixels>, distance: Pixels) -> Point<Pixels> {
    let way = to - from;
    let length = f32::from(way.x).hypot(way.y.into());
    let share = (f32::from(distance) / length).min(0.5);
    from + point(way.x * share, way.y * share)
}
