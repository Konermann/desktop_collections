//! Lets the settings react to the pointer.
//!
//! The pages only leave marks in their picture, for example "this row leans toward the pointer". Right
//! before a picture is shown, [`Effects`] looks for the marks in a copy of it, colors the row below the
//! pointer and moves whatever leans. While the pointer moves, no page is drawn again.
mod effects;
mod floating;
mod mark;
mod moving;
mod resting;
mod wheel;

pub use effects::{Effects, follow_pointer};
pub use floating::{Floating, Way};
use gpui::{Canvas, Rgba, Styled, px};
pub use mark::{Cover, Id, Lean, Mark, lid, mark};
pub use resting::{pointed_at, pointer_place};

/// The element around it turns into this color while the pointer is there.
pub fn highlight(id: Id, radius: f32, color: Rgba) -> Canvas<()> {
    mark(Mark::Highlight {
        id,
        radius,
        inset: 0.0,
        color,
    })
}

/// Text and symbols that come after it turn into this color together with that highlight.
pub fn ink(id: Id, color: Rgba) -> Canvas<()> {
    mark(Mark::Ink { id, color })
}

/// The element around it leans toward the pointer, and sinks a little while it is pressed.
pub fn giving_way(id: Id) -> Canvas<()> {
    let lean = Lean::Whole;
    let reach = (1.5, 1.0);
    mark(Mark::Leaning { id, reach, lean })
}

/// Everything that comes after it leans toward the pointer, by this many points at most.
pub fn leaning(id: Id, reach: (f32, f32)) -> Canvas<()> {
    let lean = Lean::Content;
    // What is as large as the element around it stays, like a ring for the keyboard focus.
    mark(Mark::Leaning { id, reach, lean }).inset(px(1.0))
}
