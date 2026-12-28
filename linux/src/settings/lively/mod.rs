//! Lets the settings react to the pointer.
//!
//! The pages only leave marks in their picture, for example "this row leans toward the pointer". Right
//! before a picture is shown, [`Effects`] looks for the marks in a copy of it, lights the boxes around the
//! pointer and moves whatever leans. While the pointer moves, no page is drawn again.
mod effects;
mod floating;
mod mark;
mod moving;
mod spring;

use crate::style::Palette;
pub use effects::{Effects, follow_pointer};
pub use floating::{Floating, Way};
use gpui::{Canvas, Edges, Rgba, Styled, px};
pub use mark::{Cover, Id, Lean, Mark, lid, mark};

/// The light of the pointer falls on the element around it.
pub fn light(radius: f32, color: Rgba, p: Palette) -> Canvas<()> {
    light_on(Edges::all(true), radius, color, p)
}

/// The same for a part of something, whose edge does not shine at all sides.
pub fn light_on(sides: Edges<bool>, radius: f32, color: Rgba, p: Palette) -> Canvas<()> {
    mark(Mark::Lit {
        radius,
        color: color.alpha(if p.dark { 0.17 } else { 0.12 }),
        sides,
    })
}

/// The element around it turns into this color while the pointer is there.
pub fn highlight(id: Id, radius: f32, color: Rgba) -> Canvas<()> {
    mark(Mark::Highlight {
        id,
        radius,
        inset: 0.0,
        color,
    })
}

/// The element around it leans toward the pointer, and sinks a little while it is pressed.
pub fn giving_way(id: Id) -> Canvas<()> {
    let lean = Lean::Whole;
    let reach = (2.0, 1.5);
    mark(Mark::Leaning { id, reach, lean })
}

/// Everything that comes after it leans toward the pointer, by this many points at most.
pub fn leaning(id: Id, reach: (f32, f32)) -> Canvas<()> {
    let lean = Lean::Content;
    // What is as large as the element around it stays, like a ring for the keyboard focus.
    mark(Mark::Leaning { id, reach, lean }).inset(px(1.0))
}
