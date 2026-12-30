//! Colors and other things that the switcher and the settings share. The colors are those of macOS, so
//! that both apps look the same.
use gpui::{
    AnyView, App, BoxShadow, Context, Div, FontWeight, Render, Rgba, SharedString, Window, div,
    hsla, prelude::*, px, rgb,
};
use std::borrow::Cow;

/// Part of the program, so that the app looks the same everywhere. Other scripts than Latin, Greek and
/// Cyrillic come from the fonts of the system.
pub const FONT: &str = "Inter";

pub fn fonts() -> Vec<Cow<'static, [u8]>> {
    vec![
        Cow::Borrowed(include_bytes!("../assets/fonts/Inter-Regular.ttf")),
        Cow::Borrowed(include_bytes!("../assets/fonts/Inter-Medium.ttf")),
        Cow::Borrowed(include_bytes!("../assets/fonts/Inter-SemiBold.ttf")),
        Cow::Borrowed(include_bytes!("../assets/fonts/Inter-Bold.ttf")),
    ]
}

pub const MEDIUM: FontWeight = FontWeight::MEDIUM;
pub const SEMIBOLD: FontWeight = FontWeight::SEMIBOLD;
pub const BOLD: FontWeight = FontWeight::BOLD;

#[derive(Clone, Copy)]
pub struct Palette {
    pub dark: bool,
    /// Text, from the most to the least important.
    pub label: Rgba,
    pub secondary: Rgba,
    pub tertiary: Rgba,
    /// Thin lines.
    pub line: Rgba,
    /// Whatever is selected or on.
    pub accent: Rgba,
    pub link: Rgba,
    /// Borders and areas. Small text has a darker red and green in light mode.
    pub red: Rgba,
    pub green: Rgba,
    pub red_text: Rgba,
    pub green_text: Rgba,
    /// Behind the white text of a button that nobody can undo.
    pub danger: Rgba,
    pub orange: Rgba,
    /// Quick Access.
    pub blue: Rgba,
    /// A page of the settings, the side bar, a menu, the wall behind the small switcher.
    pub window: Rgba,
    pub side: Rgba,
    pub menu: Rgba,
    pub wall: Rgba,
    /// A box on a page, a button, and a switch that is off with its knob.
    pub card: Rgba,
    pub button: Rgba,
    pub track: Rgba,
    pub knob: Rgba,
}

impl Palette {
    pub fn new(dark: bool) -> Self {
        if dark {
            let white = rgb(0xffffff);
            Self {
                dark,
                label: white.alpha(0.85),
                secondary: white.alpha(0.55),
                tertiary: white.alpha(0.25),
                line: white.alpha(0.1),
                accent: rgb(0x007aff),
                link: rgb(0x419cff),
                red: rgb(0xff4245),
                green: rgb(0x30d158),
                red_text: rgb(0xff5c60),
                green_text: rgb(0x30d158),
                danger: rgb(0xd5363b),
                orange: rgb(0xff9230),
                blue: rgb(0x6babff),
                window: rgb(0x1e1e1e),
                side: rgb(0x292929),
                menu: rgb(0x2c2c2e),
                wall: rgb(0x191919),
                card: white.alpha(0.055),
                button: white.alpha(0.08),
                track: white.alpha(0.1),
                knob: rgb(0xe3e3e3),
            }
        } else {
            let black = rgb(0x000000);
            Self {
                dark,
                label: black.alpha(0.85),
                secondary: black.alpha(0.55),
                tertiary: black.alpha(0.26),
                line: black.alpha(0.1),
                accent: rgb(0x007aff),
                link: rgb(0x0068da),
                red: rgb(0xff383c),
                green: rgb(0x34c759),
                red_text: rgb(0xd70015),
                green_text: rgb(0x1b7431),
                danger: rgb(0xcf222e),
                orange: rgb(0xff8d28),
                blue: rgb(0x143d85),
                window: rgb(0xffffff),
                side: rgb(0xf2f2f2),
                menu: rgb(0xfcfcfd),
                wall: rgb(0xf7f7f7),
                card: black.alpha(0.04),
                button: black.alpha(0.08),
                track: black.alpha(0.1),
                knob: rgb(0xffffff),
            }
        }
    }

    /// The color of text with another strength, for example for areas.
    pub fn ink(&self, strength: f32) -> Rgba {
        self.label.alpha(strength)
    }

    /// The colors on the panel of the switcher. Text is stronger there, because any window can shine
    /// through.
    pub fn on_panel(self) -> Self {
        let (blue, red_text, secondary) = if self.dark {
            (rgb(0x7dbbff), self.red, 0.8)
        } else {
            (rgb(0x195096), self.red_text, 0.75)
        };
        Self {
            label: self.ink(0.98),
            secondary: self.ink(secondary),
            tertiary: self.ink(0.5),
            blue,
            red_text,
            ..self
        }
    }

    /// The background of the switcher. A desktop without blur would show windows between the icons, so
    /// it gets a nearly solid one.
    pub fn panel(&self, blurred: bool) -> Rgba {
        match (self.dark, blurred) {
            (true, true) => rgb(0x171719).alpha(0.69),
            (true, false) => rgb(0x1f2024).alpha(0.96),
            (false, true) => rgb(0xececf0).alpha(0.78),
            (false, false) => rgb(0xf1f1f4).alpha(0.96),
        }
    }
}

struct Tooltip {
    text: SharedString,
    palette: Palette,
}

impl Render for Tooltip {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div()
            .pt(px(16.0))
            .pl(px(4.0))
            .child(tooltip_box(self.text.clone(), self.palette))
    }
}

pub fn tooltip_box(text: SharedString, p: Palette) -> Div {
    div()
        .max_w(px(330.0))
        .px(px(8.0))
        .py(px(5.0))
        .rounded(px(6.0))
        .bg(p.menu)
        .border_1()
        .border_color(p.line)
        .text_color(p.label)
        .text_size(px(11.0))
        .line_height(px(15.0))
        .font_family(FONT)
        .shadow(vec![shadow(3.0, 10.0)])
        .child(text)
}

/// The shadow of something that floats above the window.
pub fn shadow(distance: f32, blur: f32) -> BoxShadow {
    BoxShadow::new(px(0.0), px(distance), hsla(0.0, 0.0, 0.0, 0.25)).blur_radius(px(blur))
}

pub fn tooltip_view(
    text: impl Into<SharedString>,
    palette: Palette,
) -> impl Fn(&mut Window, &mut App) -> AnyView + 'static {
    let text = text.into();
    move |_, cx| {
        let text = text.clone();
        cx.new(move |_| Tooltip { text, palette }).into()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::{FontRun, PlatformTextSystem};

    /// Our copy of the text system remembers lines, so that the switcher opens faster.
    #[test]
    fn known_lines_look_like_new_ones() {
        let system = gpui_platform_linux::CosmicTextSystem::new_without_system_fonts(FONT);
        system.add_fonts(fonts()).unwrap();
        let line = |text: &str, size: f32, weight: FontWeight| {
            let mut font = gpui::font(FONT);
            font.weight = weight;
            let run = FontRun {
                len: text.len(),
                font_id: system.font_id(&font).unwrap(),
            };
            format!("{:?}", system.layout_line(text, px(size), &[run]))
        };
        let usual = line("Not sorted yet", 13.0, MEDIUM);
        assert_ne!(line("Not sorted yet", 14.0, MEDIUM), usual);
        assert_ne!(line("Not sorted yet", 13.0, BOLD), usual);
        assert_ne!(line("Not sorted yes", 13.0, MEDIUM), usual);
        // More lines than it remembers.
        for number in 0..3000 {
            line(&number.to_string(), 13.0, MEDIUM);
            if number % 500 == 0 {
                assert_eq!(line("Not sorted yet", 13.0, MEDIUM), usual);
            }
        }
        assert_eq!(line("Not sorted yet", 13.0, MEDIUM), usual);
    }

    /// Contrast as defined by the Web Content Accessibility Guidelines.
    fn contrast(a: Rgba, b: Rgba) -> f32 {
        let luminance = |color: Rgba| {
            let linear = |value: f32| {
                if value <= 0.04045 {
                    value / 12.92
                } else {
                    ((value + 0.055) / 1.055).powf(2.4)
                }
            };
            0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
        };
        let (a, b) = (luminance(a) + 0.05, luminance(b) + 0.05);
        a.max(b) / a.min(b)
    }

    #[test]
    fn text_stays_readable() {
        for p in [Palette::new(true), Palette::new(false)] {
            let on_window = |color: Rgba| p.window.blend(color);
            let backgrounds = [
                p.window,
                p.side,
                p.menu,
                p.wall,
                on_window(p.card),
                on_window(p.button),
            ];
            for background in backgrounds {
                for (name, text) in [
                    ("label", p.label),
                    ("secondary", p.secondary),
                    ("link", p.link),
                    ("red", p.red_text),
                    ("green", p.green_text),
                ] {
                    let contrast = contrast(background.blend(text), background);
                    assert!(contrast >= 4.0, "{name}, {}: {contrast}", p.dark);
                }
            }
            for text in [p.label, p.secondary, p.red_text] {
                let background = on_window(p.card);
                assert!(contrast(background.blend(text), background) >= 4.5);
            }
        }
    }

    #[test]
    fn the_switcher_is_readable_above_any_window() {
        for dark in [true, false] {
            let p = Palette::new(dark).on_panel();
            for window in [rgb(0x000000), rgb(0xffffff)] {
                for blurred in [true, false] {
                    let background = window.blend(p.panel(blurred));
                    for text in [p.label, p.secondary] {
                        assert!(contrast(background.blend(text), background) >= 4.5);
                    }
                }
            }
        }
    }
}
