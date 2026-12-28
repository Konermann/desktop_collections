//! Draws the pieces of the page. Each of them has a mark, so that it can go its own way later.
use super::arrangement::{ADD_BUTTON, Title};
use super::content::{App, Bubble};
use super::geometry::{Point, Rect, Size};
use super::looks::LARGEST_GROWTH;
use super::motion::Part;
use super::scene::{Element, Shown};
use super::stage::{Drawn, Piece, Stage};
use crate::icons::growing_icon;
use crate::overlay::text_width;
use crate::settings::icons::{Symbol, symbol};
use crate::settings::lively::{Mark, mark};
use crate::settings::widgets::clear;
use crate::style::{MEDIUM, Palette, SEMIBOLD};
use gpui::{Div, FontWeight, SharedString, Window, div, prelude::*, px, rgb};

const NAME: f32 = 13.0;
pub const NAME_HEIGHT: f64 = 18.0;
const LONGEST_NAME: f64 = 170.0;
/// Between the name of a bubble and its apps.
const NAME_GAP: f64 = 7.0;
const NOTE: f32 = 10.5;
pub const NOTE_HEIGHT: f64 = 14.0;
/// The dot before the name of the visible collection.
const DOT: f64 = 7.0;
const DOT_GAP: f64 = 5.0;
/// Space for the dots on both sides of a name.
const DOTS: f64 = 30.0;
const LABEL: f32 = 11.5;
pub const LABEL_HEIGHT: f64 = 20.0;
/// How much of its space an icon fills. Those of Linux go up to their edge.
const FILLED: f64 = 0.9;
/// Letters can be a bit larger than their line.
const ROOM: f32 = 4.0;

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
fn short_name(app: &str, space: f64, window: &Window) -> SharedString {
    const COMPANIES: [&str; 5] = ["Adobe", "Google", "JetBrains", "LibreOffice", "Microsoft"];
    let short = app
        .split_once(' ')
        .filter(|(company, _)| COMPANIES.contains(company))
        .filter(|_| wide(window, app, NOTE, FontWeight::NORMAL) > space)
        .map_or(app, |(_, product)| product);
    SharedString::new(short)
}

/// A line of small text in the middle of its box.
fn small_text(text: impl Into<SharedString>) -> Div {
    div()
        .absolute()
        .inset_0()
        .truncate()
        .text_center()
        .text_size(px(NOTE))
        .line_height(px(NOTE_HEIGHT as f32))
        .child(text.into())
}

/// Draws the page for a stage, which then moves its pieces.
pub struct Drawing<'a> {
    pub stage: &'a Stage,
    pub palette: Palette,
    /// Pixels per point.
    pub grid: f64,
    pub drawn: Drawn,
}

impl Drawing<'_> {
    /// Text and pictures are sharp on whole pixels.
    fn on_grid(&self, frame: Rect) -> Rect {
        let corner = |value: f64| (value * self.grid).round() / self.grid;
        Rect {
            x: corner(frame.x),
            y: corner(frame.y),
            ..frame
        }
    }

    /// A box for a piece, seen from the corner of the box around it. Nothing if nobody can see it.
    fn piece(&mut self, piece: Piece, size: Size, corner: Point) -> Option<Div> {
        let look = self.stage.rest(&piece)?;
        let frame = self.on_grid(Rect::around(look.middle, size.width, size.height));
        let mark = mark(Mark::Floating(self.drawn.len())).inset(px(-ROOM));
        self.drawn.push((piece, look));
        Some(at(frame.moved(-corner.x, -corner.y)).child(mark))
    }

    pub fn app(&mut self, app: &App, theme: &str, window: &Window) -> Option<Div> {
        let scene = &self.stage.scene;
        let scale = scene.layout().scale();
        let (cell, rest) = (scale.cell(), scene.rest(&Part::App(app.id.clone()))?);
        let frame = self.on_grid(Rect::around(rest.center, cell.width, cell.height));
        let corner = Point::new(frame.x, frame.y);
        let length = (scale.icon * FILLED / 2.0).round() * 2.0;
        let icon = Piece::Icon(app.id.clone());
        let icon = self.piece(icon, Size::new(length, length), corner)?;
        let picture = growing_icon(
            theme,
            &app.icon,
            &app.name,
            length as f32,
            (length * (1.0 + LARGEST_GROWTH)) as f32,
            1.0,
            self.palette,
        );
        // Without a name, a cell has the size of its icon.
        let space = cell.width.max(58.0) - 4.0;
        let name = Piece::Name(app.id.clone());
        let name = self.piece(name, Size::new(space, NOTE_HEIGHT), corner);
        let name = name.map(|name| name.child(small_text(short_name(&app.name, space, window))));
        Some(at(frame).child(icon.child(picture)).children(name))
    }

    /// The button that adds an app.
    pub fn add_button(&mut self, bubble: &Bubble, is_pointed_at: bool) -> Option<Div> {
        let p = self.palette;
        let ink = match (p.dark, is_pointed_at) {
            (true, false) => 0.13,
            (true, true) => 0.24,
            (false, false) => 0.08,
            (false, true) => 0.16,
        };
        let piece = Piece::Add(bubble.place.clone());
        let button = self.piece(piece, Size::new(ADD_BUTTON, ADD_BUTTON), Point::default())?;
        let circle = div()
            .absolute()
            .inset_0()
            .flex()
            .items_center()
            .justify_center()
            .rounded(px(ADD_BUTTON as f32 / 2.0))
            .bg(p.ink(ink))
            .text_color(if is_pointed_at { p.label } else { p.secondary })
            .child(symbol(Symbol::Plus, ADD_BUTTON as f32 * 0.44));
        Some(button.child(circle))
    }

    /// The name of a bubble, and a note below it.
    pub fn title(&mut self, shown: &Shown, shows_name: bool, shows_dots: bool) -> Option<Div> {
        let p = self.palette;
        let bubble = &shown.bubble;
        let rest = self.stage.scene.rest(&Part::Title(bubble.place.clone()))?;
        let size = shown.title.size(1.0);
        let frame = self.on_grid(Rect::around(rest.center, size.width, size.height));
        let corner = Point::new(frame.x, frame.y);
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
                .inset_0()
                .flex()
                .justify_center()
                .child(name)
        });
        let dots = shows_dots.then(|| {
            div()
                .absolute()
                .left(px((DOTS + size.width) as f32 + 8.0))
                .top(px(NAME_HEIGHT as f32 / 2.0 - 1.5))
                .flex()
                .gap(px(2.5))
                .children([(); 3].map(|()| dot(3.0).bg(p.secondary)))
        });
        let line = Size::new(size.width + 2.0 * DOTS, NAME_HEIGHT);
        let line = self.piece(Piece::Title(bubble.place.clone()), line, corner)?;
        let line = line.children(name).children(dots);
        let title = at(frame).whitespace_nowrap().child(line);
        if bubble.note.is_empty() {
            return Some(title);
        }
        let note = Piece::Note(bubble.place.clone());
        let note = self.piece(note, Size::new(size.width, NOTE_HEIGHT), corner);
        let text = small_text(bubble.note).text_color(p.secondary);
        Some(title.children(note.map(|note| note.child(text))))
    }

    /// Shows where the keyboard is.
    pub fn ring(&mut self, element: &Element) -> Option<Div> {
        let scene = &self.stage.scene;
        let frame = scene.frame_with(element, &|part| scene.rest(&part))?;
        let piece = Piece::Around(element.clone());
        let ring = self.piece(
            piece,
            Size::new(frame.width, frame.height),
            Point::default(),
        )?;
        let line = div()
            .absolute()
            .inset_0()
            .rounded(px(9.0))
            .border_2()
            .border_color(self.palette.accent)
            .bg(clear());
        Some(ring.child(line))
    }

    /// Says next to the pointer what happens when somebody lets go.
    pub fn label(&mut self, text: String, window: &Window) -> Option<Div> {
        let width = (wide(window, &text, LABEL, MEDIUM) + 18.0).min(self.stage.size.width);
        let size = Size::new(width, LABEL_HEIGHT);
        let label = self.piece(Piece::Label(size), size, Point::default())?;
        let words = div()
            .absolute()
            .inset_0()
            .px(px(9.0))
            .rounded(px(LABEL_HEIGHT as f32 / 2.0))
            .bg(self.palette.accent)
            .text_color(rgb(0xffffff))
            .text_size(px(LABEL))
            .line_height(px(LABEL_HEIGHT as f32))
            .font_weight(MEDIUM)
            .text_center()
            .truncate()
            .child(text);
        Some(label.child(words))
    }

    /// Stands in the place of a name until somebody leaves it.
    pub fn name_field(&mut self, bubble: &Bubble, field: impl IntoElement) -> Option<Div> {
        let piece = Piece::Title(bubble.place.clone());
        let place = self.piece(piece, Size::new(150.0, 24.0), Point::default())?;
        // The bubble behind it does not react to clicks into the field.
        Some(
            place
                .occlude()
                .child(div().absolute().inset_0().child(field)),
        )
    }
}
