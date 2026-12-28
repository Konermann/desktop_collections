//! What a page tells about its parts, inside of its own picture.
use gpui::{
    Bounds, Canvas, Corners, Edges, Hsla, PaintQuad, Pixels, Quad, Rgba, Styled, Window, canvas,
    fill, px,
};
use std::hash::{DefaultHasher, Hash, Hasher};
use std::panic::Location;

/// The box or the control that a mark belongs to, and the row in it. It stays the same if the page
/// scrolls.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Id {
    place: u32,
    row: u32,
}

impl Id {
    pub fn new(name: impl Hash) -> Self {
        let mut hasher = DefaultHasher::new();
        name.hash(&mut hasher);
        // A number of a picture has no space for more.
        let place = (hasher.finish() & 0xff_ffff) as u32;
        Self { place, row: 0 }
    }

    /// Something that only one line of the code makes.
    #[track_caller]
    pub fn of_caller() -> Self {
        Self::new(Location::caller())
    }

    pub fn row(self, index: usize) -> Self {
        Self {
            row: index as u32,
            ..self
        }
    }

    pub fn is_beside(self, other: Self) -> bool {
        self.place == other.place
    }
}

/// What leans toward the pointer.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Lean {
    /// Everything that lies above the mark. The background of a row stays.
    Content,
    /// Everything inside. It also sinks a little while it is pressed.
    Whole,
}

/// What lies above the page. It never moves along with something below.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cover {
    /// The page below it still reacts to the pointer, like below help.
    Glass,
    Solid,
    /// Nothing else reacts, not even around it.
    Alone,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Mark {
    /// The light of the pointer falls on this box, as much as the color is opaque.
    Lit {
        radius: f32,
        color: Rgba,
        /// Where its edge shines. The corners between two of these sides are round.
        sides: Edges<bool>,
    },
    /// Turns into this color while the pointer is there. It slides from row to row.
    Highlight {
        id: Id,
        radius: f32,
        /// Whole points around the visible part.
        inset: f32,
        /// Never opaque.
        color: Rgba,
    },
    /// Leans toward the pointer, by this many points at most.
    Leaning {
        id: Id,
        reach: (f32, f32),
        lean: Lean,
    },
    /// Everything above it fades in when it is new, and glides from this many points further down.
    Arriving {
        id: Id,
        from: f32,
    },
    /// Slides if it changes its place in the track.
    Knob(Id),
    Track(Id),
    Cover(Cover),
    /// Everything on it goes its own way, as the part of [`Floating`](super::Floating) with this number.
    Floating(usize),
    /// The graphics card draws the glass of [`Floating`](super::Floating) here.
    Glass,
}

/// A mark is a rectangle whose color nobody can see. The hue says that it is one. No other color has a
/// hue above 1.
const HUE: f32 = 16.0;
const ALPHA: f32 = 0.0001;

impl Mark {
    /// It lies below everything that comes after it.
    pub fn paint(self, bounds: Bounds<Pixels>, window: &mut Window) {
        window.paint_quad(self.quad(bounds));
    }

    fn quad(self, bounds: Bounds<Pixels>) -> PaintQuad {
        let both = |id: Id| (id.place as f32, id.row as f32);
        let (kind, [a, b, c, d, e]) = match self {
            Self::Lit {
                radius,
                color,
                sides,
            } => {
                let sides = [sides.top, sides.right, sides.bottom, sides.left];
                let sides = sides.iter().fold(0, |sum, side| 2 * sum + u8::from(*side));
                (0.0, [radius, pack(color), color.a, sides.into(), 0.0])
            }
            Self::Highlight {
                id,
                radius,
                inset,
                color,
            } => {
                let (place, row) = both(id);
                (1.0, [radius, pack(color), inset + color.a, place, row])
            }
            Self::Leaning { id, reach, lean } => {
                let (place, row) = both(id);
                let whole = f32::from(lean == Lean::Whole);
                (2.0, [reach.0, reach.1, whole, place, row])
            }
            Self::Arriving { id, from } => {
                let (place, row) = both(id);
                (3.0, [from, 0.0, 0.0, place, row])
            }
            Self::Knob(id) => {
                let (place, row) = both(id);
                (4.0, [0.0, 0.0, 0.0, place, row])
            }
            Self::Track(id) => {
                let (place, row) = both(id);
                (5.0, [0.0, 0.0, 0.0, place, row])
            }
            Self::Cover(cover) => {
                let cover = f32::from(cover as u8);
                (6.0, [cover, 0.0, 0.0, 0.0, 0.0])
            }
            Self::Floating(part) => (7.0, [part as f32, 0.0, 0.0, 0.0, 0.0]),
            Self::Glass => (8.0, [0.0; 5]),
        };
        let first = Hsla {
            h: HUE + kind,
            s: a,
            l: b,
            a: ALPHA,
        };
        PaintQuad {
            bounds,
            corner_radii: Corners::default(),
            background: first.into(),
            border_widths: Edges::default(),
            // Without a border, its color is free for more numbers.
            border_color: Hsla {
                h: c,
                s: d,
                l: e,
                a: 0.0,
            },
            border_style: Default::default(),
        }
    }

    pub fn read(quad: &Quad) -> Option<Self> {
        let first = quad.background.as_solid().filter(|color| color.h >= HUE)?;
        let (a, b) = (first.s, first.l);
        let Hsla {
            h: c, s: d, l: e, ..
        } = quad.border_color;
        let id = Id {
            place: d as u32,
            row: e as u32,
        };
        Some(match (first.h - HUE) as u32 {
            0 => {
                let is_lit = |side: u32| d as u32 & side != 0;
                Self::Lit {
                    radius: a,
                    color: unpack(b, c),
                    sides: Edges {
                        top: is_lit(8),
                        right: is_lit(4),
                        bottom: is_lit(2),
                        left: is_lit(1),
                    },
                }
            }
            1 => Self::Highlight {
                id,
                radius: a,
                inset: c.floor(),
                color: unpack(b, c.fract()),
            },
            2 => Self::Leaning {
                id,
                reach: (a, b),
                lean: if c == 0.0 { Lean::Content } else { Lean::Whole },
            },
            3 => Self::Arriving { id, from: a },
            4 => Self::Knob(id),
            5 => Self::Track(id),
            7 => Self::Floating(a as usize),
            8 => Self::Glass,
            _ => Self::Cover(match a as u8 {
                0 => Cover::Glass,
                1 => Cover::Solid,
                _ => Cover::Alone,
            }),
        })
    }
}

/// How visible the page is that has left a mark.
pub fn opacity(mark: &Quad) -> f32 {
    let color = mark.background.as_solid();
    color.map_or(0.0, |color| color.a / ALPHA)
}

/// A color without its opacity as one number.
fn pack(color: Rgba) -> f32 {
    let parts = [color.r, color.g, color.b].map(|part| (part.clamp(0.0, 1.0) * 255.0).round());
    (parts[0] * 256.0 + parts[1]) * 256.0 + parts[2]
}

fn unpack(number: f32, alpha: f32) -> Rgba {
    gpui::rgb(number as u32).alpha(alpha)
}

/// Marks the element around it, up to its border. It lies below everything that comes after it.
pub fn mark(mark: Mark) -> Canvas<()> {
    canvas(
        |_, _, _| {},
        move |bounds, (), window, _| mark.paint(bounds, window),
    )
    .absolute()
    .inset(px(0.0))
}

/// Everything after it lies above everything before it, wherever both go.
pub fn lid() -> Canvas<()> {
    let color = Rgba::default().alpha(ALPHA);
    canvas(
        |_, _, _| {},
        move |bounds, (), window, _| window.paint_quad(fill(bounds, color)),
    )
    .absolute()
    .inset(px(0.0))
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;
    use gpui::{ContentMask, ScaledPixels, point};

    /// What GPUI makes of a mark on a display with this scale.
    pub fn painted(mark: Mark, bounds: Bounds<Pixels>, scale: f32, order: u32) -> Quad {
        let quad = mark.quad(bounds);
        let end = ScaledPixels(4000.0);
        Quad {
            order,
            bounds: quad.bounds.scale(scale),
            content_mask: ContentMask {
                bounds: Bounds::from_corners(Default::default(), point(end, end)),
            },
            background: quad.background,
            border_color: quad.border_color,
            ..Quad::default()
        }
    }

    #[test]
    fn marks_survive_the_picture() {
        let id = Id::new("switch").row(7);
        let blue = gpui::rgb(0x007aff);
        let marks = [
            Mark::Lit {
                radius: 10.0,
                color: blue.alpha(0.17),
                sides: Edges {
                    top: true,
                    right: false,
                    bottom: false,
                    left: true,
                },
            },
            Mark::Leaning {
                id,
                reach: (2.0, 1.5),
                lean: Lean::Whole,
            },
            Mark::Leaning {
                id,
                reach: (2.0, 1.0),
                lean: Lean::Content,
            },
            Mark::Arriving { id, from: -14.0 },
            Mark::Knob(id),
            Mark::Track(id),
            Mark::Cover(Cover::Glass),
            Mark::Cover(Cover::Solid),
            Mark::Cover(Cover::Alone),
            Mark::Floating(700),
            Mark::Glass,
        ];
        for mark in marks {
            let quad = painted(mark, Bounds::default(), 2.0, 1);
            assert_eq!(Mark::read(&quad), Some(mark));
            assert!((opacity(&quad) - 1.0).abs() < 0.001);
            assert!(!quad.background.is_transparent(), "GPUI would leave it out");
        }
        let highlight = Mark::Highlight {
            id,
            radius: 7.0,
            inset: 3.0,
            color: blue.alpha(0.1),
        };
        let read = Mark::read(&painted(highlight, Bounds::default(), 1.5, 1));
        let Some(Mark::Highlight {
            id: read_id,
            inset,
            color,
            ..
        }) = read
        else {
            panic!("{read:?}");
        };
        assert_eq!((read_id, inset, color.b), (id, 3.0, blue.b));
        assert!((color.a - 0.1).abs() < 0.0001);
        let quad = Quad {
            background: gpui::rgb(0xff0000).into(),
            ..Quad::default()
        };
        assert_eq!(Mark::read(&quad), None);
    }

    #[test]
    fn rows_know_their_box() {
        let boxes = [Id::of_caller(), Id::of_caller()];
        assert_ne!(boxes[0], boxes[1]);
        assert!(boxes[0].row(0).is_beside(boxes[0].row(900)));
        assert!(!boxes[0].row(0).is_beside(boxes[1].row(0)));
        assert_ne!(boxes[0].row(1), boxes[0].row(2));
        assert_eq!(boxes[0].row(3).row(1), boxes[0].row(1));
    }
}
