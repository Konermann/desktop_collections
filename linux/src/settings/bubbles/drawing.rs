//! Draws the parts of the bubbles.
use super::content::{App, Bubble};
use super::geometry::{Point, Rect, Size};
use super::layout::Scale;
use super::looks::LARGEST_GROWTH;
use super::motion::Pose;
use super::painter::POINTS_PER_PIXEL;
use super::scene::{Shown, Title, icon_frame};
use crate::icons::growing_icon;
use crate::overlay::text_width;
use crate::settings::icons::{Symbol, symbol};
use crate::settings::widgets::clear;
use crate::style::{MEDIUM, Palette, SEMIBOLD};
use gpui::{
    Bounds, Corners, Div, FontWeight, IntoElement, RenderImage, SharedString, Window, canvas, div,
    point, prelude::*, px, rgb, size,
};
use std::sync::Arc;

const NAME: f32 = 13.0;
const NAME_HEIGHT: f64 = 18.0;
const LONGEST_NAME: f64 = 170.0;
/// Between the name of a bubble and its apps.
const NAME_GAP: f64 = 7.0;
const NOTE: f32 = 10.5;
const NOTE_HEIGHT: f64 = 14.0;
/// The dot before the name of the visible collection.
const DOT: f64 = 7.0;
const DOT_GAP: f64 = 5.0;
const LABEL: f32 = 11.5;
const LABEL_HEIGHT: f64 = 20.0;
/// How much of its space an icon fills. Those of Linux go up to their edge.
const FILLED: f64 = 0.9;

/// An empty box at this place.
pub fn at(frame: Rect) -> Div {
    div()
        .absolute()
        .left(px(frame.x as f32))
        .top(px(frame.y as f32))
        .w(px(frame.width as f32))
        .h(px(frame.height as f32))
}

fn wide(window: &Window, text: &str, size: f32, weight: FontWeight) -> f64 {
    f64::from(text_width(window, text, size, weight).ceil())
}

/// How much space the name of a bubble needs, with its dot and some space before the apps.
pub fn title_size(bubble: &Bubble, window: &Window) -> Title {
    let name = (wide(window, &bubble.name, NAME, SEMIBOLD) + 2.0).min(LONGEST_NAME);
    let dot = if bubble.is_visible {
        2.0 * (DOT + DOT_GAP)
    } else {
        0.0
    };
    let note = if bubble.note.is_empty() {
        Size::default()
    } else {
        let width = wide(window, bubble.note, NOTE, FontWeight::NORMAL);
        Size::new(width + 2.0, NOTE_HEIGHT)
    };
    Title {
        name: Size::new(name + dot, NAME_HEIGHT + NAME_GAP),
        note,
    }
}

/// Without the company if there is not enough space, so that "Microsoft Word" does not become
/// "Microsoft...".
pub fn short_name(app: &str, space: f64, window: &Window) -> SharedString {
    const COMPANIES: [&str; 5] = ["Adobe", "Google", "JetBrains", "LibreOffice", "Microsoft"];
    let short = app
        .split_once(' ')
        .filter(|(company, _)| COMPANIES.contains(company))
        .filter(|_| wide(window, app, NOTE, FontWeight::NORMAL) > space)
        .map_or(app, |(_, product)| product);
    SharedString::new(short)
}

/// The picture is small, and the graphics card enlarges it. One transparent pixel is around it.
pub fn clouds(picture: Arc<RenderImage>) -> impl IntoElement {
    canvas(
        |_, _, _| (),
        move |area, (), window, _| {
            let pixel = px(POINTS_PER_PIXEL);
            let pixels = picture.size(0);
            let length = |count: gpui::DevicePixels| pixel * i32::from(count) as f32;
            let all = Bounds::new(
                area.origin - point(pixel, pixel),
                size(length(pixels.width), length(pixels.height)),
            );
            let _ = window.paint_image(area, all, Corners::default(), picture, 0, false);
        },
    )
    .absolute()
    .inset_0()
}

/// How an app looks in a moment.
pub struct AppLook<'a> {
    pub app: &'a App,
    pub name: SharedString,
    pub pose: Pose,
    pub scale: &'a Scale,
    /// How much larger the icon is than usual, 0.1 for a tenth.
    pub growth: f64,
    pub is_dragged: bool,
    /// Pixels per point if the app rests. It then gets whole pixels, so that its icon is sharp.
    pub grid: Option<f64>,
}

impl AppLook<'_> {
    pub fn draw(self, theme: &str, p: Palette) -> Div {
        let Self { app, pose, .. } = self;
        let cell = self.scale.cell();
        let mut frame = Rect::around(pose.center, cell.width, cell.height);
        let largest = (self.scale.icon * FILLED / 2.0).round() * 2.0;
        let length = largest * pose.size / self.scale.icon * (1.0 + self.growth);
        let mut icon = Rect::around(icon_frame(pose).center(), length, length);
        if let Some(grid) = self.grid {
            let corner = |value: f64| (value * grid).round() / grid;
            icon.x = corner(icon.x);
            icon.y = corner(icon.y);
            frame.x = corner(frame.x);
            frame.y = corner(frame.y);
        }
        let largest = largest * (1.0 + LARGEST_GROWTH);
        let picture = growing_icon(
            theme,
            &app.icon,
            &app.name,
            length as f32,
            largest as f32,
            1.0,
            p,
        );
        let name = (pose.names > 0.0 && !self.is_dragged).then(|| {
            let bottom = icon_frame(pose).bottom() - frame.y;
            div()
                .absolute()
                .left(px(2.0))
                .right(px(2.0))
                .top(px(bottom as f32 + 2.0))
                .h(px(NOTE_HEIGHT as f32))
                .truncate()
                .text_center()
                .text_size(px(NOTE))
                .line_height(px(NOTE_HEIGHT as f32))
                .opacity(pose.names as f32)
                .child(self.name)
        });
        at(frame)
            .opacity(pose.opacity as f32)
            .child(at(icon.moved(-frame.x, -frame.y)).child(picture))
            .children(name)
    }
}

/// The button that adds an app.
pub fn add_button(pose: Pose, is_pointed_at: bool, p: Palette) -> Div {
    let ink = match (p.dark, is_pointed_at) {
        (true, false) => 0.13,
        (true, true) => 0.24,
        (false, false) => 0.08,
        (false, true) => 0.16,
    };
    let length = pose.size as f32;
    at(icon_frame(pose))
        .opacity(pose.opacity as f32)
        .flex()
        .items_center()
        .justify_center()
        .rounded(px(length / 2.0))
        .bg(p.ink(ink))
        .text_color(if is_pointed_at { p.label } else { p.secondary })
        .child(symbol(Symbol::Plus, length * 0.44))
}

/// The name of a bubble, and a note below it.
pub fn title(shown: &Shown, pose: Pose, shows_name: bool, shows_dots: bool, p: Palette) -> Div {
    let bubble = &shown.bubble;
    let size = shown.title.size(1.0);
    // Without its note, the name moves down to the middle.
    let missing = if bubble.note.is_empty() {
        0.0
    } else {
        NOTE_HEIGHT * (1.0 - pose.names)
    };
    let center = pose.center.moved(0.0, missing / 2.0);
    let dot = |size: f64| div().size(px(size as f32)).rounded(px(size as f32 / 2.0));
    let here = bubble.is_visible.then(|| {
        dot(DOT)
            .absolute()
            .left(px(-(DOT + DOT_GAP) as f32))
            .top(px(((NAME_HEIGHT - DOT) / 2.0) as f32))
            .bg(p.accent)
    });
    let name = shows_name.then(|| {
        let name = div()
            .relative()
            .max_w(px(LONGEST_NAME as f32))
            .h_full()
            .text_size(px(NAME))
            .line_height(px(NAME_HEIGHT as f32))
            .font_weight(SEMIBOLD)
            .children(here)
            .child(div().truncate().child(bubble.name.clone()));
        div()
            .absolute()
            .top_0()
            .left_0()
            .right_0()
            .h(px(NAME_HEIGHT as f32))
            .flex()
            .justify_center()
            .child(name)
    });
    let dots = shows_dots.then(|| {
        div()
            .absolute()
            .left(px(size.width as f32 + 8.0))
            .top(px(NAME_HEIGHT as f32 / 2.0 - 1.5))
            .flex()
            .gap(px(2.5))
            .children([(); 3].map(|()| dot(3.0).bg(p.secondary)))
    });
    let note = (pose.names > 0.0 && !bubble.note.is_empty()).then(|| {
        div()
            .absolute()
            .top(px(NAME_HEIGHT as f32))
            .left_0()
            .right_0()
            .h(px(NOTE_HEIGHT as f32))
            .text_center()
            .text_size(px(NOTE))
            .line_height(px(NOTE_HEIGHT as f32))
            .text_color(p.secondary)
            .opacity(pose.names as f32)
            .child(bubble.note)
    });
    at(Rect::around(center, size.width, size.height))
        .opacity(pose.opacity as f32)
        .whitespace_nowrap()
        .children(name)
        .children(dots)
        .children(note)
}

/// Shows where the keyboard is.
pub fn ring(frame: Rect, p: Palette) -> Div {
    at(frame)
        .rounded(px(9.0))
        .border_2()
        .border_color(p.accent)
        .bg(clear())
}

/// Says next to the pointer what happens when somebody lets go.
pub fn drag_label(text: String, icon: Rect, area: Rect, p: Palette, window: &Window) -> Div {
    let width = (wide(window, &text, LABEL, MEDIUM) + 18.0).min(area.width);
    let corner = Point::new(
        (icon.center().x - width / 2.0).clamp(area.x, area.right() - width),
        (icon.bottom() + 5.0).min(area.bottom() - LABEL_HEIGHT),
    );
    at(Rect::new(corner.x, corner.y, width, LABEL_HEIGHT))
        .px(px(9.0))
        .rounded(px(LABEL_HEIGHT as f32 / 2.0))
        .bg(p.accent)
        .text_color(rgb(0xffffff))
        .text_size(px(LABEL))
        .line_height(px(LABEL_HEIGHT as f32))
        .font_weight(MEDIUM)
        .text_center()
        .truncate()
        .child(text)
}
