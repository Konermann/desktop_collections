//! Where the keys are. Their numbers are those of the Linux kernel.

pub mod code {
    pub const ESC: u32 = 1;
    pub const BACKSPACE: u32 = 14;
    pub const TAB: u32 = 15;
    pub const RETURN: u32 = 28;
    pub const CTRL: u32 = 29;
    pub const SHIFT: u32 = 42;
    pub const RIGHT_SHIFT: u32 = 54;
    pub const ALT: u32 = 56;
    pub const SPACE: u32 = 57;
    pub const CAPS: u32 = 58;
    pub const BESIDE_SHIFT: u32 = 86;
    pub const RO: u32 = 89;
    pub const HENKAN: u32 = 92;
    pub const KANA: u32 = 93;
    pub const MUHENKAN: u32 = 94;
    pub const RIGHT_CTRL: u32 = 97;
    pub const RIGHT_ALT: u32 = 100;
    pub const UP: u32 = 103;
    pub const LEFT: u32 = 105;
    pub const RIGHT: u32 = 106;
    pub const DOWN: u32 = 108;
    pub const DELETE: u32 = 111;
    pub const APPLE_KANA: u32 = 122;
    pub const APPLE_EISU: u32 = 123;
    pub const YEN: u32 = 124;
    pub const META: u32 = 125;
    pub const RIGHT_META: u32 = 126;
    pub const FN: u32 = 464;
    /// Touch ID or a lock. The kernel does not know it.
    pub const POWER: u32 = 1000;

    /// F1 to F12.
    pub const FUNCTIONS: [u32; 12] = [59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 87, 88];
    /// The keys for 1 to 9 and 0.
    pub const DIGITS: [u32; 10] = [2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
}

/// Keyboards for the Americas, for Europe and most other places, and for Japan.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Shape {
    Ansi,
    Iso,
    Jis,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Model {
    pub shape: Shape,
    /// Then Meta is next to the space bar.
    pub is_apple: bool,
}

/// Layouts of places with ANSI keyboards.
const ANSI_LAYOUTS: [&str; 9] = [
    "English",
    "Chinese",
    "Filipino",
    "Indian",
    "Korean",
    "Polish",
    "Taiwanese",
    "Thai",
    "Vietnamese",
];

impl Model {
    /// Nothing tells the shape of a keyboard for sure. `chosen` is the model from the settings of KDE,
    /// and `devices` the list of input devices of the kernel.
    pub fn guess(layout: &str, chosen: &str, devices: &str) -> Self {
        let has = |parts: &[&str]| parts.iter().any(|part| chosen.contains(part));
        let is_ansi_place = ANSI_LAYOUTS.iter().any(|name| layout.starts_with(name));
        let shape = if has(&["jis", "106"]) || layout.starts_with("Japanese") {
            Shape::Jis
        } else if has(&["iso", "102"]) {
            Shape::Iso
        } else if has(&["ansi", "101", "104"])
            || is_ansi_place && !layout.starts_with("English (UK")
        {
            Shape::Ansi
        } else {
            Shape::Iso
        };
        // Only real keyboards have this handler.
        let mut keyboards = devices
            .split("\n\n")
            .filter(|device| device.contains("sysrq"));
        let is_apple = keyboards.any(|device| {
            ["Apple", "Vendor=05ac", "Vendor=004c"]
                .iter()
                .any(|sign| device.contains(sign))
        });
        Self {
            shape,
            is_apple: is_apple || has(&["apple", "macbook", "macintosh"]),
        }
    }

    /// Some keys give the shape away.
    pub fn with_pressed(self, key: u32) -> Self {
        let shape = match (key, self.shape) {
            (code::BESIDE_SHIFT, Shape::Ansi) => Shape::Iso,
            (code::YEN | code::RO | code::HENKAN | code::MUHENKAN, _) => Shape::Jis,
            (_, shape) => shape,
        };
        Self { shape, ..self }
    }
}

/// One is the width of a normal key.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Key {
    pub code: u32,
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
    /// How much is missing at the lower left of a Return key that goes over two rows.
    pub notch: f32,
}

pub struct Plan {
    pub width: f32,
    pub keys: Vec<Key>,
}

const FUNCTION_HEIGHT: f32 = 0.64;
pub const HEIGHT: f32 = FUNCTION_HEIGHT + 5.0;

type Row = Vec<(u32, f32)>;

fn row(first: &[(u32, f32)], normal: &[&[u32]]) -> Row {
    let normal = normal.iter().flat_map(|codes| codes.iter());
    first
        .iter()
        .copied()
        .chain(normal.map(|code| (*code, 1.0)))
        .collect()
}

impl Plan {
    pub fn new(model: Model) -> Self {
        use code::*;
        let Model { shape, is_apple } = model;
        let width: f32 = if is_apple { 14.5 } else { 15.0 };
        let (top, middle, bottom) = (
            [16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27],
            [30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40],
            [44, 45, 46, 47, 48, 49, 50, 51, 52, 53],
        );
        // The last key of a row takes the space that is left.
        let functions = (
            row(&[(ESC, 1.5)], &[&FUNCTIONS]),
            Some(if is_apple { POWER } else { DELETE }),
        );
        let has_large_return = shape != Shape::Ansi;
        let numbers = match shape {
            Shape::Jis if is_apple => row(&[(2, 1.5)], &[&DIGITS[1..], &[12, 13, YEN]]),
            Shape::Jis => row(&[], &[&[41], &DIGITS, &[12, 13, YEN]]),
            _ => row(&[], &[&[41], &DIGITS, &[12, 13]]),
        };
        let first = row(&[(TAB, 1.5)], &[&top]);
        let caps = if shape == Shape::Jis && is_apple {
            CTRL
        } else {
            CAPS
        };
        let second = if has_large_return {
            (row(&[(caps, 1.75)], &[&middle, &[43]]), None)
        } else {
            (row(&[(caps, 1.75)], &[&middle]), Some(RETURN))
        };
        let third = match shape {
            Shape::Ansi => row(&[(SHIFT, 2.25)], &[&bottom]),
            Shape::Iso => row(&[(SHIFT, 1.25), (BESIDE_SHIFT, 1.0)], &[&bottom]),
            Shape::Jis if is_apple => row(&[(SHIFT, 1.75)], &[&bottom, &[RO]]),
            Shape::Jis => row(&[(SHIFT, 2.25)], &[&bottom, &[RO]]),
        };
        let last = match (is_apple, shape) {
            (true, Shape::Jis) => vec![
                (CAPS, 1.0),
                (ALT, 1.0),
                (META, 1.25),
                (APPLE_EISU, 1.0),
                (SPACE, 4.0),
                (APPLE_KANA, 1.0),
                (RIGHT_META, 1.25),
                (FN, 1.0),
            ],
            (true, _) => vec![
                (FN, 1.0),
                (CTRL, 1.0),
                (ALT, 1.0),
                (META, 1.25),
                (SPACE, 5.0),
                (RIGHT_META, 1.25),
                (RIGHT_ALT, 1.0),
            ],
            (false, Shape::Jis) => vec![
                (CTRL, 1.25),
                (META, 1.25),
                (ALT, 1.25),
                (MUHENKAN, 1.0),
                (SPACE, 3.0),
                (HENKAN, 1.0),
                (KANA, 1.0),
                (RIGHT_ALT, 1.0),
                (RIGHT_CTRL, 1.25),
            ],
            (false, _) => vec![
                (CTRL, 1.25),
                (META, 1.25),
                (ALT, 1.25),
                (SPACE, 5.75),
                (RIGHT_ALT, 1.25),
                (RIGHT_CTRL, 1.25),
            ],
        };
        let rows = [
            functions,
            (numbers, Some(BACKSPACE)),
            (first, (!has_large_return).then_some(43)),
            second,
            (third, Some(RIGHT_SHIFT)),
            (last, None),
        ];

        let mut keys = Vec::new();
        let mut y = 0.0;
        for (index, (row, last)) in rows.into_iter().enumerate() {
            let height = if index == 0 { FUNCTION_HEIGHT } else { 1.0 };
            let used: f32 = row.iter().map(|(_, width)| width).sum();
            let mut x = 0.0;
            for (code, key_width) in row.into_iter().chain(last.map(|code| (code, width - used))) {
                keys.push(Key {
                    code,
                    x,
                    y,
                    width: key_width,
                    height,
                    notch: 0.0,
                });
                x += key_width;
            }
            y += height;
        }
        if has_large_return {
            keys.push(Key {
                code: RETURN,
                x: 13.5,
                y: FUNCTION_HEIGHT + 1.0,
                width: width - 13.5,
                height: 2.0,
                notch: 0.25,
            });
        }
        let arrows = [
            (LEFT, 3.0, 0.5),
            (UP, 2.0, 0.0),
            (DOWN, 2.0, 0.5),
            (RIGHT, 1.0, 0.5),
        ];
        keys.extend(arrows.map(|(code, from_right, below)| Key {
            code,
            x: width - from_right,
            y: HEIGHT - 1.0 + below,
            width: 1.0,
            height: 0.5,
            notch: 0.0,
        }));
        Self { width, keys }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeSet;

    const SHAPES: [Shape; 3] = [Shape::Ansi, Shape::Iso, Shape::Jis];

    #[test]
    fn keys_fill_the_keyboard() {
        for (shape, is_apple) in SHAPES
            .iter()
            .flat_map(|shape| [(*shape, true), (*shape, false)])
        {
            let plan = Plan::new(Model { shape, is_apple });
            let codes: BTreeSet<u32> = plan.keys.iter().map(|key| key.code).collect();
            assert_eq!(
                codes.len(),
                plan.keys.len(),
                "{shape:?}: a key is there twice"
            );
            let mut area = 0.0;
            for (index, key) in plan.keys.iter().enumerate() {
                assert!(
                    key.x >= 0.0 && key.x + key.width <= plan.width + 0.001,
                    "{key:?}"
                );
                assert!(
                    key.y >= 0.0 && key.y + key.height <= HEIGHT + 0.001,
                    "{key:?}"
                );
                area += key.width * key.height - key.notch;
                // The large Return key goes around the key at its left.
                for other in plan.keys[index + 1..]
                    .iter()
                    .filter(|other| other.notch + key.notch == 0.0)
                {
                    let width = (key.x + key.width).min(other.x + other.width) - key.x.max(other.x);
                    let height =
                        (key.y + key.height).min(other.y + other.height) - key.y.max(other.y);
                    assert!(
                        width < 0.001 || height < 0.001,
                        "{shape:?}: {key:?} covers {other:?}"
                    );
                }
            }
            // Only the places beside the upper arrow are free.
            assert!(
                (area - (plan.width * HEIGHT - 1.0)).abs() < 0.01,
                "{shape:?}: {area}"
            );
        }
    }

    #[test]
    fn the_model_is_a_good_guess() {
        let shape = |layout: &str, chosen: &str| Model::guess(layout, chosen, "").shape;
        assert_eq!(shape("German", ""), Shape::Iso);
        assert_eq!(shape("English (US)", "pc105"), Shape::Ansi);
        assert_eq!(shape("English (UK)", ""), Shape::Iso);
        assert_eq!(shape("Japanese", "pc105"), Shape::Jis);
        assert_eq!(shape("German", "pc104"), Shape::Ansi);
        assert_eq!(shape("English (US)", "applealu_iso"), Shape::Iso);

        let devices = "I: Bus=0011 Vendor=0001 Product=0001\nN: Name=\"AT Translated Set 2 keyboard\"\nH: Handlers=sysrq kbd event3\n\n\
                       I: Bus=0005 Vendor=004c Product=0265\nN: Name=\"Trackpad\"\nH: Handlers=mouse2 event9";
        assert!(!Model::guess("German", "", devices).is_apple);
        let devices = devices.replace("mouse2", "sysrq kbd");
        assert!(Model::guess("German", "", &devices).is_apple);

        let guessed = Model::guess("English (US)", "", "");
        assert_eq!(guessed.with_pressed(code::BESIDE_SHIFT).shape, Shape::Iso);
        assert_eq!(guessed.with_pressed(code::TAB), guessed);
    }
}
