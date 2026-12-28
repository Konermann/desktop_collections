//! Pictures of apps. Each size that is needed gets a picture of its own, because a large one drawn
//! small looks rough.
use crate::style::{Palette, SEMIBOLD};
use gpui::{
    AnyElement, App, Asset, DevicePixels, ImageCacheError, Img, RenderImage, SharedString,
    StyledImage, SvgRenderer, SvgSize, Window, div, img, prelude::*, px, size,
};
use image::{Frame, ImageBuffer, Rgba, RgbaImage, imageops};
use std::cell::RefCell;
use std::collections::HashMap;
use std::fs::OpenOptions;
use std::io::Read;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};

/// Widths of the pictures in pixels. Icons of other sizes use the next larger one.
const WIDTHS: [u16; 13] = [16, 20, 24, 32, 40, 48, 64, 80, 96, 128, 176, 256, 384];

/// How many bytes the pictures of other sizes may take. That is several times what one small switcher needs,
/// so that it does not load them again for every answer that somebody looks at.
const OTHER_SIZES: usize = 16 << 20;

/// Large enough for the detailed drawing of an icon theme. Small sizes often have a simpler one.
const DETAILED: u16 = 256;

const FALLBACK: &str = "application-x-executable";

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
struct AppIcon {
    /// Empty for the icon of this app.
    theme: SharedString,
    name: SharedString,
    width: u16,
}

impl AppIcon {
    fn new(theme: &str, name: &str) -> Self {
        let theme = if theme.is_empty() { "breeze" } else { theme };
        Self {
            theme: SharedString::new(theme),
            name: SharedString::new(name),
            width: WIDTHS[0],
        }
    }

    /// The picture of this app.
    fn own() -> Self {
        Self {
            theme: SharedString::default(),
            name: SharedString::default(),
            width: WIDTHS[0],
        }
    }

    fn covering(&self, pixels: f32) -> Self {
        let width = WIDTHS.into_iter().find(|&width| f32::from(width) >= pixels);
        Self {
            width: width.unwrap_or(WIDTHS[WIDTHS.len() - 1]),
            ..self.clone()
        }
    }

    /// GPUI also makes icons a whole number of pixels wide.
    fn exactly(&self, pixels: f32) -> Self {
        let largest = WIDTHS[WIDTHS.len() - 1];
        Self {
            width: (pixels.ceil() as u16).clamp(1, largest),
            ..self.clone()
        }
    }

    fn bytes(&self) -> usize {
        usize::from(self.width).pow(2) * 4
    }
}

/// How large the picture of an icon is.
#[derive(Clone, Copy)]
enum Detail {
    /// Exactly as large as the icon, so that each pixel is right.
    Exact,
    /// Good for all sizes up to this one, in points.
    UpTo(f32),
}

struct AppIcons;

impl Asset for AppIcons {
    type Source = AppIcon;
    type Output = Option<Arc<RenderImage>>;

    fn load(
        icon: Self::Source,
        cx: &mut App,
    ) -> impl Future<Output = Self::Output> + Send + 'static {
        let svg = cx.svg_renderer();
        async move { draw(&icon, &svg) }
    }
}

thread_local! {
    /// The last picture of every icon. It fills the gap while another size is being prepared.
    static LAST: RefCell<HashMap<(SharedString, SharedString), Arc<RenderImage>>> = RefCell::default();
    static OTHERS: RefCell<Others> = RefCell::default();
}

/// The pictures in other sizes than the usual ones.
#[derive(Default)]
struct Others {
    /// When each of them was needed last.
    uses: HashMap<AppIcon, u64>,
    latest: u64,
    bytes: usize,
}

impl Others {
    /// Returns the ones that have to go, because nobody has needed them for the longest time.
    fn need(&mut self, icon: &AppIcon) -> Vec<AppIcon> {
        self.latest += 1;
        if self.uses.insert(icon.clone(), self.latest).is_none() {
            self.bytes += icon.bytes();
        }
        let mut gone = Vec::new();
        while self.bytes > OTHER_SIZES
            && let Some(oldest) = self.uses.iter().min_by_key(|(_, latest)| **latest)
        {
            let oldest = oldest.0.clone();
            self.uses.remove(&oldest);
            self.bytes -= oldest.bytes();
            gone.push(oldest);
        }
        gone
    }
}

/// Icons of all sizes would need too much memory.
fn remember(icon: &AppIcon, cx: &mut App) {
    if WIDTHS.contains(&icon.width) {
        return;
    }
    for icon in OTHERS.with_borrow_mut(|others| others.need(icon)) {
        cx.remove_asset::<AppIcons>(&icon);
    }
}

fn picture(
    icon: &AppIcon,
    window: &mut Window,
    cx: &mut App,
) -> Option<Result<Arc<RenderImage>, ImageCacheError>> {
    let key = (icon.theme.clone(), icon.name.clone());
    match window.use_asset::<AppIcons>(icon, cx) {
        Some(Some(picture)) => {
            LAST.with_borrow_mut(|last| last.insert(key, picture.clone()));
            Some(Ok(picture))
        }
        Some(None) => Some(Err(ImageCacheError::Asset("No icon".into()))),
        None => LAST.with_borrow(|last| last.get(&key).cloned().map(Ok)),
    }
}

/// Prepares icons, so that they are there when the switcher opens.
pub fn warm_icons(cx: &mut App, theme: &str, icons: &[String], pixels: &[f32]) {
    for icon in icons {
        let icon = AppIcon::new(theme, icon);
        for &pixels in pixels {
            let _ = cx.fetch_asset::<AppIcons>(&icon.covering(pixels));
        }
    }
}

/// An icon, or the first letter of the app if it has none.
pub fn icon(
    theme: &str,
    name: &str,
    label: &str,
    length: f32,
    opacity: f32,
    p: Palette,
) -> AnyElement {
    growing_icon(theme, name, label, length, length, opacity, p)
}

/// An icon in a small picture, where each pixel counts.
pub fn sharp_icon(
    theme: &str,
    name: &str,
    label: &str,
    length: f32,
    opacity: f32,
    p: Palette,
) -> AnyElement {
    with_letter(theme, name, label, length, Detail::Exact, opacity, p)
}

/// An icon that changes its size. It uses the same picture for all sizes up to the largest one, because
/// it would otherwise need a new one in every moment.
pub fn growing_icon(
    theme: &str,
    name: &str,
    label: &str,
    length: f32,
    largest: f32,
    opacity: f32,
    p: Palette,
) -> AnyElement {
    let detail = Detail::UpTo(largest);
    with_letter(theme, name, label, length, detail, opacity, p)
}

fn with_letter(
    theme: &str,
    name: &str,
    label: &str,
    length: f32,
    detail: Detail,
    opacity: f32,
    p: Palette,
) -> AnyElement {
    let source = AppIcon::new(theme, name);
    let initial = label.chars().next().unwrap_or('·').to_uppercase();
    let initial: SharedString = initial.collect::<String>().into();
    let fallback = move || {
        div()
            .size_full()
            .rounded(px(length * 0.2))
            .bg(p.button)
            .text_color(p.secondary)
            .font_weight(SEMIBOLD)
            .text_size(px(length * 0.44))
            .line_height(px(length))
            .text_center()
            .child(initial.clone())
            .into_any_element()
    };
    drawing(source, length, detail)
        .opacity(opacity)
        .with_fallback(fallback)
        .into_any_element()
}

/// The icon of this app.
pub fn own_icon(length: f32) -> AnyElement {
    drawing(AppIcon::own(), length, Detail::UpTo(length)).into_any_element()
}

fn drawing(icon: AppIcon, length: f32, detail: Detail) -> Img {
    img(move |window: &mut Window, cx: &mut App| {
        let scale = window.scale_factor();
        let icon = match detail {
            Detail::Exact => icon.exactly(length * scale),
            Detail::UpTo(largest) => icon.covering(largest * scale),
        };
        remember(&icon, cx);
        picture(&icon, window, cx)
    })
    .size(px(length))
    .flex_shrink_0()
}

fn draw_svg(bytes: &[u8], width: u16, svg: &SvgRenderer) -> Option<Arc<RenderImage>> {
    let width = DevicePixels(width.into());
    let drawing = svg.parse_svg(bytes).ok()?;
    svg.render_parsed(&drawing, SvgSize::Size(size(width, width)))
        .ok()
}

fn draw(icon: &AppIcon, svg: &SvgRenderer) -> Option<Arc<RenderImage>> {
    if icon.theme.is_empty() {
        let own = include_bytes!("../../shared/assets/icon.svg");
        return draw_svg(own, icon.width, svg);
    }
    let name = icon.name.as_ref();
    let path = if Path::new(name).is_absolute() {
        PathBuf::from(name)
    } else if valid_key(&icon.theme) && valid_key(name) {
        icon_path(&icon.theme, name).or_else(|| icon_path("breeze", FALLBACK))?
    } else {
        return None;
    };
    let extension = path.extension().and_then(|extension| extension.to_str());
    let is_drawing = match extension {
        Some("svg") => true,
        Some("png" | "jpg" | "webp") => false,
        _ => return None,
    };
    let bytes = read(&path)?;
    if is_drawing {
        return draw_svg(&bytes, icon.width, svg);
    }
    let picture = image::load_from_memory(&bytes).ok()?.into_rgba8();
    let mut picture = shrink(picture, icon.width.into());
    // GPUI wants blue first.
    for pixel in picture.pixels_mut() {
        pixel.0.swap(0, 2);
    }
    Some(Arc::new(RenderImage::new([Frame::new(picture)])))
}

fn read(path: &Path) -> Option<Vec<u8>> {
    const LIMIT: u64 = 2 * 1024 * 1024;
    let mut options = OpenOptions::new();
    // The path comes from a file of an app. Opening a pipe would wait forever.
    options
        .read(true)
        .custom_flags(libc::O_NONBLOCK | libc::O_NOCTTY);
    let file = options.open(path).ok()?;
    if !file.metadata().ok()?.is_file() {
        return None;
    }
    let mut bytes = Vec::new();
    file.take(LIMIT + 1).read_to_end(&mut bytes).ok()?;
    (bytes.len() as u64 <= LIMIT).then_some(bytes)
}

/// Makes a picture at most this wide and high. The colors of transparent pixels must not mix into the
/// others, so they get their weight first.
fn shrink(picture: RgbaImage, width: u32) -> RgbaImage {
    let largest = picture.width().max(picture.height());
    if largest <= width || width == 0 {
        return picture;
    }
    let scaled = |length: u32| (length * width).div_ceil(largest);
    let mut weighted: ImageBuffer<Rgba<f32>, Vec<f32>> =
        ImageBuffer::new(picture.width(), picture.height());
    for (from, to) in picture.pixels().zip(weighted.pixels_mut()) {
        let [red, green, blue, alpha] = from.0.map(|value| f32::from(value) / 255.0);
        *to = Rgba([red * alpha, green * alpha, blue * alpha, alpha]);
    }
    let (width, height) = (scaled(picture.width()), scaled(picture.height()));
    let filter = imageops::FilterType::CatmullRom;
    let small = imageops::resize(&weighted, width, height, filter);
    let mut result = RgbaImage::new(width, height);
    for (from, to) in small.pixels().zip(result.pixels_mut()) {
        let [red, green, blue, alpha] = from.0;
        let color = |value: f32| value / alpha.max(0.001);
        let values = [color(red), color(green), color(blue), alpha];
        *to = Rgba(values.map(|value| (value.clamp(0.0, 1.0) * 255.0).round() as u8));
    }
    result
}

fn valid_key(key: &str) -> bool {
    !key.is_empty()
        && key.len() <= 255
        && key
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'.' | b'-' | b'+'))
}

/// Icon files by theme and name.
type Paths = Mutex<HashMap<(String, String), Option<PathBuf>>>;

fn paths() -> &'static Paths {
    static PATHS: OnceLock<Paths> = OnceLock::new();
    PATHS.get_or_init(Paths::default)
}

/// Forgets where the icons are, for example because the user chose another theme.
pub fn forget_icons() {
    if let Ok(mut paths) = paths().lock() {
        paths.clear();
    }
    LAST.with_borrow_mut(HashMap::clear);
}

fn icon_path(theme: &str, name: &str) -> Option<PathBuf> {
    let key = (theme.to_string(), name.to_string());
    if let Ok(paths) = paths().lock()
        && let Some(path) = paths.get(&key)
    {
        return path.clone();
    }
    let found = freedesktop_icons::lookup(name)
        .with_theme(theme)
        .with_size(DETAILED)
        .with_cache()
        .find();
    if let Ok(mut paths) = paths().lock() {
        if paths.len() >= 1024 {
            paths.clear();
        }
        paths.insert(key, found.clone());
    }
    found
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_icon_uses_the_next_larger_picture() {
        let icon = AppIcon::new("", "firefox");
        assert_eq!(icon.theme.as_ref(), "breeze");
        let width = |pixels: f32| icon.covering(pixels).width;
        assert_eq!([width(0.0), width(16.0), width(16.5)], [16, 16, 20]);
        assert_eq!([width(166.0), width(900.0)], [176, 384]);
        // In a small picture, each size gets its own.
        let width = |pixels: f32| icon.exactly(pixels).width;
        assert_eq!([width(0.0), width(33.0), width(41.25)], [1, 33, 42]);
        assert_eq!(width(900.0), 384);
    }

    #[test]
    fn unused_sizes_go_first() {
        let icon = AppIcon::new("", "firefox");
        let mut others = Others::default();
        let mut need = |pixels: u16| {
            let gone = others.need(&icon.exactly(f32::from(pixels)));
            assert!(others.bytes <= OTHER_SIZES);
            gone.iter().map(|icon| icon.width).collect::<Vec<_>>()
        };
        // All answers of one page together.
        assert!((30..100).all(|pixels| need(pixels).is_empty()));
        assert!((30..100).all(|pixels| need(pixels).is_empty()));
        // The first one is needed again before there is no space left.
        let mut gone = Vec::new();
        for pixels in 257..310 {
            need(30);
            gone.extend(need(pixels));
        }
        let expected: Vec<u16> = (31..100).chain([257]).collect();
        assert_eq!(gone, expected);
    }

    #[test]
    fn small_pictures_keep_their_colors() {
        // The transparent half is black, as in most files. It must not darken the edge.
        let picture = RgbaImage::from_fn(64, 32, |x, _| {
            if x < 33 {
                Rgba([250, 120, 0, 255])
            } else {
                Rgba([0, 0, 0, 0])
            }
        });
        let small = shrink(picture.clone(), 16);
        assert_eq!(small.dimensions(), (16, 8));
        for pixel in small.pixels().filter(|pixel| pixel[3] > 40) {
            assert!(pixel[0] >= 248 && pixel[1].abs_diff(120) <= 2, "{pixel:?}");
        }
        assert_eq!(small.get_pixel(1, 4)[3], 255);
        assert_eq!(small.get_pixel(15, 4)[3], 0);
        assert_eq!(shrink(picture.clone(), 64), picture);
    }

    #[test]
    fn names_of_icons_cannot_leave_the_theme() {
        assert!(valid_key("org.kde.dolphin") && valid_key("application-x-executable"));
        for name in ["", "../secret", "a/b", "a b"] {
            assert!(!valid_key(name));
        }
    }
}
