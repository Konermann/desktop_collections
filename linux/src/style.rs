use gpui::{
    AnyElement, AnyView, App, AssetSource, BoxShadow, Context, Div, FontWeight, ImgResourceLoader,
    Render, Resource, Rgba, SharedString, StyledImage, Window, div, hsla, img, prelude::*, px, rgb,
    rgba,
};
use std::borrow::Cow;
use std::collections::HashMap;
use std::fs::OpenOptions;
use std::io::Read;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

#[derive(Clone, Copy)]
pub struct Palette {
    pub surface: Rgba,
    pub well: Rgba,
    pub raised: Rgba,
    pub hover: Rgba,
    pub line: Rgba,
    pub text: Rgba,
    pub dim: Rgba,
    pub quiet: Rgba,
    pub blue: Rgba,
    pub accent: Rgba,
    pub overlay: Rgba,
    pub overlay_line: Rgba,
    pub select: Rgba,
    pub red: Rgba,
    pub green: Rgba,
    pub shared: Rgba,
    /// The sidebar of the settings, a box on a page and a button.
    pub side: Rgba,
    pub card: Rgba,
    pub control: Rgba,
    pub control_hover: Rgba,
    /// A switch that is off.
    pub track: Rgba,
    /// The wall behind the small switcher, from the top left to the bottom right.
    pub wall: [Rgba; 2],
}

impl Palette {
    pub fn new(dark: bool) -> Self {
        if dark {
            Self {
                surface: rgb(0x252527),
                well: rgb(0x1d1d1f),
                raised: rgb(0x353538),
                hover: rgb(0x424246),
                line: rgb(0x3e3e42),
                text: rgb(0xf6f6f7),
                dim: rgb(0xc0c0c5),
                quiet: rgb(0xa6a6ae),
                blue: rgb(0x2698ff),
                accent: rgb(0x0076ed),
                overlay: rgba(0x444447fe),
                overlay_line: rgba(0xffffff29),
                select: rgba(0x2d83db59),
                red: rgb(0xff6560),
                green: rgb(0x62dc79),
                shared: rgb(0x4c9ce7),
                side: rgb(0x1e1e20),
                card: rgb(0x2d2d30),
                control: rgb(0x3b3b3f),
                control_hover: rgb(0x48484d),
                track: rgb(0x68686f),
                wall: [rgb(0x26374f), rgb(0x40314d)],
            }
        } else {
            Self {
                surface: rgb(0xf5f5f6),
                well: rgb(0xffffff),
                raised: rgb(0xe8e8ed),
                hover: rgb(0xdcdce2),
                line: rgb(0xd2d2d7),
                text: rgb(0x18181b),
                dim: rgb(0x4c4d54),
                quiet: rgb(0x5c5d64),
                blue: rgb(0x086ec7),
                accent: rgb(0x006cdc),
                overlay: rgba(0xf6f6f9fe),
                overlay_line: rgba(0x4b4e6138),
                select: rgba(0x2d83db44),
                red: rgb(0xa51f23),
                green: rgb(0x14702c),
                shared: rgb(0x125ba8),
                side: rgb(0xebebef),
                card: rgb(0xffffff),
                control: rgb(0xe9e9ee),
                control_hover: rgb(0xdddde3),
                track: rgb(0x94949d),
                wall: [rgb(0xb9cde6), rgb(0xd9c6df)],
            }
        }
    }
}

pub const MEDIUM: FontWeight = FontWeight::MEDIUM;
pub const BOLD: FontWeight = FontWeight::BOLD;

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
        .px(px(9.0))
        .py(px(6.0))
        .rounded(px(6.0))
        .bg(p.well)
        .border_1()
        .border_color(p.line)
        .text_color(p.text)
        .text_size(px(11.5))
        .line_height(px(15.5))
        .font_family("Inter")
        .shadow(vec![shadow(4.0, 12.0)])
        .child(text)
}

/// The shadow of something that floats above the window.
pub fn shadow(distance: f32, blur: f32) -> BoxShadow {
    BoxShadow::new(px(0.0), px(distance), hsla(0.0, 0.0, 0.0, 0.28)).blur_radius(px(blur))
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

fn icon_source(theme: &str, name: &str) -> Resource {
    let theme = if theme.is_empty() { "breeze" } else { theme };
    Resource::Embedded(format!("{theme}/{name}").into())
}

pub fn warm_icons(cx: &mut App, theme: &str, icons: &[String]) {
    for icon in icons {
        let _ = cx.fetch_asset::<ImgResourceLoader>(&icon_source(theme, icon));
    }
}

pub fn icon(
    theme: &str,
    name: &str,
    label: &str,
    size: f32,
    opacity: f32,
    p: Palette,
) -> AnyElement {
    let source = gpui::ImageSource::Resource(icon_source(theme, name));
    let initial: SharedString = label
        .chars()
        .next()
        .unwrap_or('·')
        .to_uppercase()
        .collect::<String>()
        .into();
    let fallback = move || {
        div()
            .size_full()
            .rounded(px(size * 0.19))
            .bg(p.raised)
            .text_color(p.dim)
            .font_weight(BOLD)
            .text_size(px(size * 0.44))
            .flex()
            .items_center()
            .justify_center()
            .child(initial.clone())
            .into_any_element()
    };
    div()
        .size(px(size))
        .flex_shrink_0()
        .opacity(opacity)
        .child(img(source).size_full().with_fallback(fallback))
        .into_any_element()
}

/// GPUI resolves these local resources on its async asset executor.
pub struct DesktopIcons;

impl AssetSource for DesktopIcons {
    fn load(&self, source: &str) -> gpui::Result<Option<Cow<'static, [u8]>>> {
        let Some((theme, name)) = source.split_once('/') else {
            return Ok(None);
        };
        let path = Path::new(name);
        let path = if path.is_absolute() {
            Some(path.to_path_buf())
        } else if valid_icon_key(theme) && valid_icon_key(name) {
            icon_path(theme, name).or_else(|| icon_path("breeze", "application-x-executable"))
        } else {
            None
        };
        let Some(path) = path else { return Ok(None) };
        if !matches!(
            path.extension().and_then(|extension| extension.to_str()),
            Some("png" | "svg" | "jpg" | "webp")
        ) {
            return Ok(None);
        }
        let file = OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NONBLOCK | libc::O_NOCTTY)
            .open(path)?;
        if !file.metadata()?.is_file() {
            return Ok(None);
        }
        const LIMIT: u64 = 2 * 1024 * 1024;
        let mut bytes = Vec::new();
        file.take(LIMIT + 1).read_to_end(&mut bytes)?;
        Ok((bytes.len() as u64 <= LIMIT).then_some(Cow::Owned(bytes)))
    }

    fn list(&self, _: &str) -> gpui::Result<Vec<SharedString>> {
        Ok(Vec::new())
    }
}

fn valid_icon_key(key: &str) -> bool {
    !key.is_empty()
        && key.len() <= 255
        && key
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'.' | b'-' | b'+'))
}

/// Icon files by theme and name.
type IconCache = Mutex<HashMap<(String, String), Option<PathBuf>>>;

fn icon_cache() -> &'static IconCache {
    static CACHE: OnceLock<IconCache> = OnceLock::new();
    CACHE.get_or_init(IconCache::default)
}

pub fn clear_icon_cache() {
    if let Ok(mut cache) = icon_cache().lock() {
        cache.clear();
    }
}

fn icon_path(theme: &str, name: &str) -> Option<PathBuf> {
    let key = (theme.to_string(), name.to_string());
    if let Ok(cache) = icon_cache().lock()
        && let Some(cached) = cache.get(&key)
    {
        return cached.clone();
    }
    let found = freedesktop_icons::lookup(name)
        .with_theme(theme)
        .with_size(96)
        .with_cache()
        .find();
    if let Ok(mut cache) = icon_cache().lock() {
        if cache.len() >= 1024 {
            cache.clear();
        }
        cache.insert(key, found.clone());
    }
    found
}

#[cfg(test)]
mod tests {
    use super::*;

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
        for palette in [Palette::new(true), Palette::new(false)] {
            for text in [palette.text, palette.dim] {
                for background in [
                    palette.overlay,
                    palette.surface,
                    palette.well,
                    palette.raised,
                    palette.side,
                    palette.card,
                    palette.control,
                    palette.control_hover,
                ] {
                    assert!(contrast(text, background) >= 4.5);
                }
            }
            for background in [palette.surface, palette.side, palette.card] {
                assert!(contrast(palette.quiet, background) >= 4.5);
            }
            assert!(contrast(palette.red, palette.card) >= 4.5);
            assert!(contrast(palette.track, rgb(0xffffff)) >= 2.9);
        }
    }
}
