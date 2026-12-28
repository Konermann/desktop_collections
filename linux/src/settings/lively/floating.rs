//! Parts of a page that move on their own, while the page itself is not drawn again.
use gpui::Point;

/// How a part looks now, compared with how its page has drawn it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Way {
    /// In points.
    pub offset: Point<f32>,
    /// Around its middle.
    pub scale: f32,
    pub opacity: f32,
}

pub trait Floating {
    /// Whether the next picture differs from this one.
    fn is_moving(&self) -> bool;

    /// Whether the last picture had a place for it. Other pages have none.
    fn set_visible(&mut self, is_visible: bool);

    fn way(&self, part: usize) -> Way;

    /// What only the graphics card can draw: a shader and the numbers for it. `scale` is the number of
    /// pixels per point.
    fn glass(&self, scale: f32) -> (&'static str, Vec<[f32; 4]>);
}
