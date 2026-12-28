// Desktop Collections addition under Apache-2.0.
//! Changes a finished picture right before it is shown. That way, something can follow the pointer
//! without the window being drawn again.

use crate::Drawing;
use gpui::{Bounds, PathCurve, PathPaint, PathTile, Point, ScaledPixels, Scene, point};

pub trait SceneEffects {
    /// Whether the next picture differs from this one, even if nobody draws the window again.
    fn is_moving(&self) -> bool;

    /// Changes a copy of the picture. The renderer does the rest.
    fn apply(&mut self, scene: &mut Scene, scale_factor: f32) -> Changes;
}

/// What nobody can change in the picture itself.
#[derive(Default)]
pub struct Changes {
    /// How the paths move.
    pub shifts: Vec<Shift>,
    pub drawing: Option<Drawing>,
}

/// Moves whatever can only be seen inside of a part of the window.
#[derive(Clone, Debug, PartialEq)]
pub struct Shift {
    pub area: Bounds<ScaledPixels>,
    /// The first path of the picture that can belong to it.
    pub first_path: usize,
    /// What lies above it and stays: everything that touches one of these areas, from this path on.
    pub covers: Vec<(usize, Bounds<ScaledPixels>)>,
    pub offset: Point<f32>,
    /// Around the middle of the area.
    pub scale: f32,
    pub opacity: f32,
}

impl Shift {
    fn contains(&self, bounds: &Bounds<ScaledPixels>) -> bool {
        let edge = ScaledPixels(0.5);
        bounds.left() >= self.area.left() - edge
            && bounds.right() <= self.area.right() + edge
            && bounds.top() >= self.area.top() - edge
            && bounds.bottom() <= self.area.bottom() + edge
    }

    pub fn takes(&self, bounds: &Bounds<ScaledPixels>, mask: &Bounds<ScaledPixels>) -> bool {
        self.contains(&bounds.intersect(mask))
    }

    pub fn takes_path(&self, index: usize, visible: Bounds<ScaledPixels>) -> bool {
        let is_above = |(first, area): &(usize, Bounds<ScaledPixels>)| {
            index >= *first && area.intersects(&visible)
        };
        index >= self.first_path
            && self.contains(&visible)
            && !self.covers.iter().any(is_above)
    }

    /// Something that is cut off inside of the area stays cut off. The area itself does not move.
    pub fn mask(&self, mask: Bounds<ScaledPixels>) -> Bounds<ScaledPixels> {
        if mask != self.area && self.contains(&mask) {
            self.bounds(mask)
        } else {
            mask
        }
    }

    pub fn point(&self, place: Point<f32>) -> Point<f32> {
        let middle = self.area.center();
        point(
            middle.x.0 + (place.x - middle.x.0) * self.scale + self.offset.x,
            middle.y.0 + (place.y - middle.y.0) * self.scale + self.offset.y,
        )
    }

    pub fn bounds(&self, bounds: Bounds<ScaledPixels>) -> Bounds<ScaledPixels> {
        let origin = self.point(bounds.origin.map(|value| value.0));
        Bounds {
            origin: origin.map(ScaledPixels),
            size: bounds.size.map(|length| length * self.scale),
        }
    }

    /// Moves a path that has just been added at the end of these lists.
    pub(crate) fn move_path(
        &self,
        paint: &mut PathPaint,
        curves: &mut [PathCurve],
        tiles: &mut [PathTile],
    ) {
        paint.bounds = self.bounds(paint.bounds);
        paint.content_mask.bounds = self.mask(paint.content_mask.bounds);
        paint.color = paint.color.opacity(self.opacity);
        for curve in curves {
            curve.p0 = self.point(curve.p0);
            curve.p1 = self.point(curve.p1);
            curve.a = curve.a.map(|value| value * self.scale);
            curve.b = curve.b.map(|value| value * self.scale);
        }
        for tile in tiles {
            for corner in [
                &mut tile.top_left,
                &mut tile.bottom_right,
                &mut tile.reference,
                &mut tile.curves_top_left,
                &mut tile.curves_bottom_right,
            ] {
                *corner = self.point(*corner);
            }
        }
    }
}

/// Everything that this renderer draws. Paths share their content, so this is cheap.
pub fn copy_scene(from: &Scene, to: &mut Scene) {
    to.shadows.clone_from(&from.shadows);
    to.quads.clone_from(&from.quads);
    to.paths.clone_from(&from.paths);
    to.underlines.clone_from(&from.underlines);
    to.monochrome_sprites.clone_from(&from.monochrome_sprites);
    to.subpixel_sprites.clone_from(&from.subpixel_sprites);
    to.polychrome_sprites.clone_from(&from.polychrome_sprites);
}
