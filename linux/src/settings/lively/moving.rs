//! Moves parts of a finished picture, together with everything that lies above them.
use gpui::{Bounds, Hsla, Point, PrimitiveBatch, Quad, Rgba, ScaledPixels, Scene};
use gpui_platform_linux::Shift;

pub type Area = Bounds<ScaledPixels>;

/// Where a rectangle is among everything else.
#[derive(Clone, Copy)]
pub struct Level {
    /// In the list of all rectangles, which is sorted.
    pub index: usize,
    pub order: u32,
}

/// Something in a picture. GPUI often gives the same order to several parts that touch each other. Of
/// these, shadows come first, then rectangles as they are in the list, and then the rest.
#[derive(Clone, Copy)]
enum Part {
    Shadow(u32),
    Quad(usize),
    Other(u32),
}

impl Part {
    /// Only has a meaning if they touch each other.
    fn is_above(self, level: Level) -> bool {
        match self {
            Self::Shadow(order) => order > level.order,
            Self::Quad(index) => index > level.index,
            Self::Other(order) => order >= level.order,
        }
    }
}

pub struct Group {
    pub shift: Shift,
    /// Only what lies above this belongs to it.
    pub ground: Option<Level>,
    /// What touches one of these areas and lies above it stays.
    pub covers: Vec<(Level, Area)>,
    /// Text and symbols turn into this color, as much as the number says.
    pub ink: Option<(Rgba, f32)>,
}

impl Group {
    /// Without what covers it.
    pub fn new(ground: Option<Level>, area: Area, offset: Point<f32>) -> Self {
        Self {
            shift: Shift {
                area,
                first_path: 0,
                covers: Vec::new(),
                offset,
                scale: 1.0,
                opacity: 1.0,
            },
            ground,
            covers: Vec::new(),
            ink: None,
        }
    }

    pub fn changes_something(&self) -> bool {
        let shift = &self.shift;
        shift.offset != Point::default()
            || shift.scale != 1.0
            || shift.opacity != 1.0
            || self.ink.is_some_and(|(_, share)| share > 0.0)
    }

    /// The new color of a text.
    fn color(&self, old: Hsla) -> Hsla {
        let Some((ink, share)) = self.ink else {
            return old.alpha(old.a * self.shift.opacity);
        };
        let old = Rgba::from(old);
        let mix = |from: f32, to: f32| from + (to - from) * share;
        let new = Rgba {
            r: mix(old.r, ink.r),
            g: mix(old.g, ink.g),
            b: mix(old.b, ink.b),
            a: mix(old.a, ink.a) * self.shift.opacity,
        };
        new.into()
    }

    fn takes(&self, part: Part, visible: &Area) -> bool {
        let is_covering =
            |(level, cover): &(Level, Area)| part.is_above(*level) && cover.intersects(visible);
        self.shift.takes(visible)
            && self.ground.is_none_or(|ground| part.is_above(ground))
            && !self.covers.iter().any(is_covering)
    }
}

/// Moves and colors everything that belongs to one of the groups, or to several of them. The renderer does
/// it for paths.
pub fn move_groups(scene: &mut Scene, mut groups: Vec<Group>) -> Vec<Shift> {
    let areas = groups.iter().map(|group| group.shift.area);
    let Some(everything) = areas.reduce(|all, area| all.union(&area)) else {
        return Vec::new();
    };
    find_paths(scene, &mut groups);
    macro_rules! move_all {
        ($list:ident, $part:expr, $area:ident, $also:expr) => {
            for (index, found) in scene.$list.iter_mut().enumerate() {
                let visible = found.$area.intersect(&found.content_mask.bounds);
                if !everything.intersects(&visible) {
                    continue;
                }
                let part = $part(index, found.order);
                for group in &groups {
                    if group.takes(part, &visible) {
                        let shift = &group.shift;
                        found.content_mask.bounds = shift.mask(found.content_mask.bounds);
                        found.$area = shift.bounds(found.$area);
                        let also: fn(&mut _, &Group) = $also;
                        also(found, group);
                    }
                }
            }
        };
    }
    let quad = |index, _| Part::Quad(index);
    let shadow = |_, order| Part::Shadow(order);
    let other = |_, order| Part::Other(order);
    move_all!(quads, quad, bounds, |quad: &mut Quad, group| {
        let shift = &group.shift;
        quad.background = quad.background.opacity(shift.opacity);
        quad.border_color.a *= shift.opacity;
        quad.corner_radii = quad.corner_radii.map(|radius| *radius * shift.scale);
    });
    move_all!(
        shadows,
        shadow,
        shape_bounds,
        |shadow: &mut gpui::Shadow, group| {
            let shift = &group.shift;
            shadow.bounds = shift.bounds(shadow.bounds);
            shadow.color.a *= shift.opacity;
        }
    );
    move_all!(
        underlines,
        other,
        bounds,
        |line: &mut gpui::Underline, group| line.color = group.color(line.color)
    );
    move_all!(
        monochrome_sprites,
        other,
        bounds,
        |text: &mut gpui::MonochromeSprite, group| text.color = group.color(text.color)
    );
    move_all!(
        subpixel_sprites,
        other,
        bounds,
        |text: &mut gpui::SubpixelSprite, group| text.color = group.color(text.color)
    );
    move_all!(
        polychrome_sprites,
        other,
        bounds,
        |picture: &mut gpui::PolychromeSprite, group| {
            let shift = &group.shift;
            picture.opacity *= shift.opacity;
            picture.corner_radii = picture.corner_radii.map(|radius| *radius * shift.scale);
        }
    );
    groups.into_iter().map(|group| group.shift).collect()
}

/// A path does not tell its order, but what is drawn before it does.
fn find_paths(scene: &Scene, groups: &mut [Group]) {
    let mut order = 0;
    // Where the paths start whose order is at least this one.
    let mut starts: Vec<(u32, usize)> = Vec::new();
    for batch in scene.batches() {
        match batch {
            PrimitiveBatch::Paths(paths) => starts.push((order, paths.start)),
            PrimitiveBatch::Quads(quads) => {
                order = scene.quads[quads].last().map_or(order, |quad| quad.order);
            }
            _ => {}
        }
    }
    let first = |level: Level| {
        let index = starts.partition_point(|(order, _)| *order < level.order);
        starts
            .get(index)
            .map_or(scene.paths.len(), |(_, start)| *start)
    };
    for group in groups {
        group.shift.first_path = group.ground.map_or(0, first);
        let covers = group.covers.iter();
        group.shift.covers = covers.map(|(level, area)| (first(*level), *area)).collect();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::{ContentMask, PaintedPath, PathBuilder, Pixels, Underline, point, px, rgb, size};

    fn area(x: f32, width: f32) -> Bounds<Pixels> {
        Bounds::new(point(px(x), px(110.0)), size(px(width), px(20.0)))
    }

    fn quad(x: f32, width: f32) -> Quad {
        let window = Bounds::new(point(px(0.0), px(0.0)), size(px(980.0), px(720.0)));
        Quad {
            bounds: area(x, width).scale(1.0),
            content_mask: ContentMask { bounds: window }.scale(1.0),
            background: rgb(0xffffff).into(),
            ..Quad::default()
        }
    }

    fn path(x: f32) -> PaintedPath {
        let mut path = PathBuilder::fill();
        path.move_to(point(px(x), px(110.0)));
        path.line_to(point(px(x + 10.0), px(110.0)));
        path.line_to(point(px(x), px(120.0)));
        path.close();
        let mask = ContentMask {
            bounds: area(0.0, 980.0),
        };
        PaintedPath::new(path.build().unwrap(), 1.0, mask, rgb(0xffffff).into())
    }

    fn line(x: f32) -> Underline {
        let Quad {
            bounds,
            content_mask,
            ..
        } = quad(x, 10.0);
        Underline {
            order: 0,
            pad: 0,
            bounds,
            content_mask,
            color: rgb(0xffffff).into(),
            thickness: ScaledPixels(1.0),
            wavy: false.into(),
        }
    }

    /// GPUI decides here what lies above what, as in a real window.
    #[test]
    fn only_what_belongs_to_a_row_moves() {
        let mut scene = Scene::default();
        // The color behind the row, and the row.
        scene.insert_primitive(quad(210.0, 380.0));
        scene.insert_primitive(quad(200.0, 400.0));
        scene.insert_primitive(quad(250.0, 50.0));
        // Far away from the help, but many layers high.
        for _ in 0..5 {
            scene.insert_primitive(line(260.0));
            scene.insert_primitive(quad(255.0, 40.0));
        }
        scene.insert_primitive(path(320.0));
        scene.insert_primitive(line(505.0));
        // Help above the row, and its mark, which nobody can see.
        scene.insert_primitive(quad(500.0, 90.0));
        scene.insert_primitive(quad(510.0, 60.0));
        scene.insert_primitive(line(515.0));
        scene.insert_primitive(path(540.0));
        scene.finish();

        let lefts = |scene: &Scene| {
            let quads = scene.quads.iter().map(|quad| quad.bounds.left().0);
            let lines = scene.underlines.iter().map(|line| line.bounds.left().0);
            let mut lefts: Vec<_> = quads.chain(lines).collect();
            lefts.sort_by(f32::total_cmp);
            lefts.dedup();
            lefts
        };
        let level = |left: f32| {
            let is_it = |quad: &Quad| quad.bounds.left().0 == left;
            let index = scene.quads.iter().position(is_it).unwrap();
            Level {
                index,
                order: scene.quads[index].order,
            }
        };
        let row = area(200.0, 400.0).scale(1.0);
        let mut group = Group::new(Some(level(200.0)), row, point(1.0, 0.0));
        group.covers = vec![(level(500.0), area(500.0, 90.0).scale(1.0))];
        let shifts = move_groups(&mut scene, vec![group]);
        assert_eq!(
            lefts(&scene),
            [
                200.0, 210.0, 251.0, 256.0, 261.0, 501.0, 506.0, 510.0, 515.0
            ]
        );
        let takes = |index, x: f32| shifts[0].takes_path(index, area(x, 10.0).scale(1.0));
        assert!(takes(0, 320.0) && !takes(1, 540.0));
    }
}
