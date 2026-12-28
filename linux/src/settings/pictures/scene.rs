//! Short scenes that show what an answer means. Squares are apps, and each collection has its color.
//! The Mac app draws the same ones.
use super::super::geometry::{Point, Rect};
use super::super::questions::Question;
use crate::motion::smootherstep;
use crate::platform::QuickMode;

/// Width and height of every picture.
pub const SIZE: (f64, f64) = (150.0, 72.0);

/// A part of a small drawing.
#[derive(Clone, Debug, PartialEq)]
pub struct Shape {
    pub kind: Kind,
    pub color: Ink,
    pub opacity: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Kind {
    Plate {
        frame: Rect,
        radius: f64,
    },
    Outline {
        frame: Rect,
        radius: f64,
        dashed: bool,
    },
    /// Leaves the first point downwards and arrives at the second one from above, if the progress is 1.
    Line {
        start: Point,
        end: Point,
        progress: f64,
    },
    /// Centered at a point.
    Text(String, Point),
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Ink {
    /// Quick Access, or the app that the picture is about.
    Special,
    FirstCollection,
    SecondCollection,
    /// The background of a switcher.
    Panel,
    Text,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scene {
    Quick(QuickMode),
    Answer(Question, bool),
    Windows { per_collection: bool },
}

/// A moment in a scene, with everything that can happen in it.
#[derive(Clone, Copy)]
struct Time(f64);

impl Time {
    /// Goes from 0 to 1.
    fn step(self, start: f64, duration: f64) -> f64 {
        smootherstep((self.0 - start) / duration)
    }

    fn at(self, start: f64) -> f64 {
        self.step(start, 0.4)
    }

    /// Goes away when the scene starts, and comes back at some time. A picture that does not move shows
    /// the result.
    fn again(self, start: f64, duration: f64) -> f64 {
        1.0 - self.step(0.1, 0.35) + self.step(start, duration)
    }

    /// Somebody presses something.
    fn press(self, start: f64) -> f64 {
        self.step(start, 0.16) - self.step(start + 0.16, 0.26)
    }
}

impl Scene {
    /// Then it starts again.
    pub fn length(self) -> f64 {
        match self {
            Self::Answer(Question::StaysOnDesktop, _) | Self::Windows { .. } => 4.2,
            _ => 3.4,
        }
    }

    /// How long nothing moves from this moment on, in seconds.
    pub fn rest(self, seconds: f64) -> f64 {
        const STEP: f64 = 1.0 / 60.0;
        let now = self.shapes(seconds);
        let steps = ((self.length() - seconds) / STEP) as u32;
        let is_still = |step: &u32| self.shapes(seconds + f64::from(*step) * STEP) == now;
        let still = (1..=steps).take_while(is_still).count();
        still as f64 * STEP
    }

    /// The first moment is also the result.
    pub fn shapes(self, seconds: f64) -> Vec<Shape> {
        let time = Time(seconds);
        match self {
            Self::Quick(QuickMode::Separate) => own_row(time),
            Self::Quick(QuickMode::Merged) => in_every_collection(time),
            Self::Quick(QuickMode::Hidden) => only_in_search(time),
            Self::Answer(question, on) => match question {
                Question::SearchesAllCollections => search(time, on),
                Question::StaysOnDesktop => up_and_down(time, on),
                Question::OpensMissingWindow => missing_window(time, on),
                Question::ShowsEachWindow => several_windows(time, on),
                Question::ConnectsSameApp => same_app(time, on),
                Question::FitsIcons => free_space(time, on),
                Question::EnlargesOftenUsedApps => often_used_app(time, on),
            },
            Self::Windows { per_collection } => windows(time, per_collection),
        }
    }
}

// Quick Access

fn own_row(time: Time) -> Vec<Shape> {
    let down = time.at(0.4) - time.at(2.1);
    [
        apps(&row(3, 14.0), Ink::Special, 1.0),
        apps(&row(5, 36.0), Ink::FirstCollection, current(1.0 - down)),
        apps(&row(3, 58.0), Ink::SecondCollection, current(down)),
    ]
    .concat()
}

fn in_every_collection(time: Time) -> Vec<Shape> {
    let down = time.at(0.4) - time.at(2.1);
    let (first, second) = (row(7, 25.0), row(5, 47.0));
    [
        apps(&first[..4], Ink::FirstCollection, current(1.0 - down)),
        apps(&first[4..], Ink::Special, current(1.0 - down)),
        apps(&second[..2], Ink::SecondCollection, current(down)),
        apps(&second[2..], Ink::Special, current(down)),
    ]
    .concat()
}

fn only_in_search(time: Time) -> Vec<Shape> {
    let typed = time.at(0.4) - time.at(2.7);
    let found = time.at(0.9) - time.at(2.7);
    [
        apps(&row(5, 25.0), Ink::FirstCollection, 1.0 - found),
        apps(
            &row(3, 47.0),
            Ink::SecondCollection,
            current(0.0) * (1.0 - found),
        ),
        search_field("no", typed, typed),
        apps(&[square(75.0, 44.0, 20.0)], Ink::Special, found),
    ]
    .concat()
}

fn same_app(time: Time, connected: bool) -> Vec<Shape> {
    let (top, bottom) = (row(3, 13.0), row(5, 57.0));
    let pressed = 1.0 + 0.25 * (time.press(0.5) + time.press(1.5));
    let (mut others, ours) = (bottom.clone(), bottom[3]);
    others.remove(3);
    let mut shapes = [
        apps(&top[1..], Ink::Special, 0.35),
        apps(&others, Ink::FirstCollection, 0.5),
        apps(
            &[scaled(top[0], pressed), scaled(ours, pressed)],
            Ink::Special,
            1.0,
        ),
    ]
    .concat();
    if connected {
        let kind = Kind::Line {
            start: Point::new(top[0].center().x, top[0].bottom() + 2.0),
            end: Point::new(ours.center().x, ours.y - 2.0),
            progress: time.again(0.7, 0.7),
        };
        shapes.push(shape(kind, Ink::Special, 1.0));
    }
    shapes
}

// Behavior

fn search(time: Time, finds_all: bool) -> Vec<Shape> {
    let (typed, found) = (time.again(0.7, 0.4), time.again(1.1, 0.6));
    let (first, second) = (row(5, 34.0), row(4, 56.0));
    let results = row_of(if finds_all { 2 } else { 1 }, 46.0, 20.0, 8.0);
    let others = |row: &[Rect], ours: usize| -> Vec<Rect> {
        let row = row.iter().enumerate();
        row.filter(|(index, _)| *index != ours)
            .map(|(_, app)| *app)
            .collect()
    };
    let elsewhere = if finds_all {
        apps(
            &[moved(second[2], results[1], found)],
            Ink::SecondCollection,
            current(found),
        )
    } else {
        apps(
            &[second[2]],
            Ink::SecondCollection,
            current(0.0) * (1.0 - found),
        )
    };
    [
        search_field("ma", typed, 1.0),
        apps(&others(&first, 1), Ink::FirstCollection, 1.0 - found),
        apps(
            &others(&second, 2),
            Ink::SecondCollection,
            current(0.0) * (1.0 - found),
        ),
        apps(
            &[moved(first[1], results[0], found)],
            Ink::FirstCollection,
            1.0,
        ),
        elsewhere,
    ]
    .concat()
}

/// A display with two windows, and the switcher in front of it.
fn up_and_down(time: Time, desktop_stays: bool) -> Vec<Shape> {
    let down = if desktop_stays {
        time.again(0.9, 0.4)
    } else {
        time.again(0.9, 0.4) - time.at(2.0) + time.at(3.1)
    };
    // An app is chosen, so that the desktop may change now. In the end, everything is as before.
    let chosen = if desktop_stays {
        time.at(2.2) - time.at(3.7)
    } else {
        0.0
    };
    let desktop = if desktop_stays { chosen } else { down };
    let display = Rect::new(27.0, 3.0, 96.0, 60.0);
    let windows = |color: Ink, opacity: f64| {
        [
            Rect::new(32.0, 8.0, 46.0, 34.0),
            Rect::new(70.0, 22.0, 48.0, 36.0),
        ]
        .map(|window| plate(window, 3.0, color, 0.5 * opacity))
        .to_vec()
    };
    let mut bottom = row_of(3, 41.0, 8.0, 4.0);
    let press = if desktop_stays { time.press(1.8) } else { 0.0 };
    bottom[0] = scaled(bottom[0], 1.0 + 0.3 * press);
    let switcher = [
        vec![plate(
            Rect::new(44.0, 18.0, 62.0, 32.0),
            6.0,
            Ink::Panel,
            1.0,
        )],
        apps(
            &row_of(4, 28.0, 8.0, 4.0),
            Ink::FirstCollection,
            current(1.0 - down),
        ),
        apps(&bottom, Ink::SecondCollection, current(down)),
    ]
    .concat();
    let switcher = switcher.into_iter().map(|part| Shape {
        opacity: part.opacity * (1.0 - chosen),
        ..part
    });
    [
        vec![
            plate(display, 5.0, Ink::FirstCollection, 0.22 * (1.0 - desktop)),
            plate(display, 5.0, Ink::SecondCollection, 0.22 * desktop),
        ],
        windows(Ink::FirstCollection, 1.0 - desktop),
        windows(Ink::SecondCollection, desktop),
        vec![
            outline(display, 5.0, false, Ink::Text, 0.45),
            plate(Rect::new(62.0, 66.0, 26.0, 3.0), 1.5, Ink::Text, 0.3),
        ],
        switcher.collect(),
    ]
    .concat()
}

fn missing_window(time: Time, opens: bool) -> Vec<Shape> {
    let place = Rect::new(48.0, 3.0, 54.0, 38.0);
    let switcher = row(5, 59.0);
    let press = time.press(0.6) + if opens { 0.0 } else { time.press(1.6) };
    let result = if opens {
        let open = time.again(0.8, 0.5);
        window(moved(switcher[2], place, open), Ink::Special, open)
    } else {
        vec![outline(place, 4.0, true, Ink::Text, 0.35)]
    };
    [
        apps(
            &[switcher[0], switcher[1], switcher[3], switcher[4]],
            Ink::FirstCollection,
            0.5,
        ),
        apps(&[scaled(switcher[2], 1.0 + 0.3 * press)], Ink::Special, 1.0),
        result,
    ]
    .concat()
}

/// Three windows of the same app, and the switcher below them.
fn several_windows(time: Time, each: bool) -> Vec<Shape> {
    let places = [10.0, 54.0, 98.0].map(|x| Rect::new(x, 4.0, 42.0, 32.0));
    // One after the other is chosen, or always the last one.
    let press = |index: usize| {
        if each {
            time.press(1.4 + 0.5 * index as f64)
        } else if index == 0 {
            time.press(0.8) + time.press(1.8)
        } else {
            0.0
        }
    };
    let spread = if each { time.again(0.8, 0.5) } else { 0.0 };
    let (few, many) = (row(5, 59.0), row(7, 59.0));
    let own = (0..3).map(|index| {
        let place = moved(few[2], many[2 + index], spread);
        scaled(place, 1.0 + 0.3 * press(index))
    });
    let others =
        [(0, 0), (1, 1), (3, 5), (4, 6)].map(|(from, to)| moved(few[from], many[to], spread));
    let own: Vec<Rect> = own.collect();
    let windows = places.iter().enumerate().flat_map(|(index, place)| {
        let is_open = if each {
            1.0
        } else {
            f64::from(u8::from(index == 0))
        };
        window(
            *place,
            Ink::Special,
            0.4 + 0.3 * is_open + 0.3 * press(index),
        )
    });
    [
        windows.collect(),
        apps(&others, Ink::FirstCollection, 0.5),
        apps(&own, Ink::Special, 1.0),
    ]
    .concat()
}

// Icons

/// Three apps have the whole width, then more of them come.
fn free_space(time: Time, used: bool) -> Vec<Shape> {
    let more = time.step(0.5, 0.6) - time.step(2.3, 0.6);
    let few = if used {
        row_of(3, 36.0, 34.0, 8.0)
    } else {
        row(3, 36.0)
    };
    let many = row(8, 36.0);
    let old: Vec<Rect> = (0..3)
        .map(|index| moved(few[index], many[index + 2], more))
        .collect();
    let new = [0, 1, 5, 6, 7].map(|index| scaled(many[index], more));
    [
        vec![plate(
            Rect::new(8.0, 12.0, 134.0, 48.0),
            9.0,
            Ink::Text,
            0.08,
        )],
        apps(&old, Ink::FirstCollection, 1.0),
        apps(&new, Ink::FirstCollection, more),
    ]
    .concat()
}

fn often_used_app(time: Time, grows: bool) -> Vec<Shape> {
    let presses = [0.7, 1.2, 1.7];
    let press: f64 = presses.iter().map(|&start| time.press(start)).sum();
    let used: f64 = presses.iter().map(|&start| time.at(start)).sum();
    let growth = if grows {
        1.0 - time.step(0.1, 0.35) + used / 3.0
    } else {
        0.0
    };
    let equal = row_of(5, 36.0, 15.0, 7.0);
    let large = Rect::new(42.0, 21.0, 30.0, 30.0);
    let small = [16.0, 80.0, 100.0, 120.0].map(|x| square(x + 6.5, 36.0, 13.0));
    let others = [0, 2, 3, 4].iter().zip(small);
    let others: Vec<Rect> = others
        .map(|(&index, small)| moved(equal[index], small, growth))
        .collect();
    [
        apps(&others, Ink::FirstCollection, 0.5),
        apps(
            &[scaled(moved(equal[1], large, growth), 1.0 + 0.15 * press)],
            Ink::Special,
            1.0,
        ),
    ]
    .concat()
}

// Windows

/// Two desktops, and the app that somebody chooses on both.
fn windows(time: Time, per_collection: bool) -> Vec<Shape> {
    let first = Rect::new(6.0, 3.0, 64.0, 44.0);
    let second = first.moved(74.0, 0.0);
    let right = time.at(0.4) - time.at(if per_collection { 3.2 } else { 1.9 });
    let desktop = |frame: Rect, color: Ink, current: f64| {
        vec![
            plate(frame, 5.0, color, 0.12 + 0.2 * current),
            outline(frame, 5.0, false, color, 0.35 + 0.65 * current),
        ]
    };
    let own_window = |desktop: Rect| {
        let frame = Rect::new(desktop.x + 12.0, desktop.y + 8.0, 40.0, 28.0);
        window(frame, Ink::Special, 1.0)
    };
    let press = 1.0 + 0.3 * time.press(1.3);
    [
        desktop(first, Ink::FirstCollection, 1.0 - right),
        desktop(second, Ink::SecondCollection, right),
        own_window(first),
        if per_collection {
            own_window(second)
        } else {
            Vec::new()
        },
        apps(
            &[scaled(square(75.0, 61.0, 14.0), press)],
            Ink::Special,
            1.0,
        ),
    ]
    .concat()
}

// Parts

fn shape(kind: Kind, color: Ink, opacity: f64) -> Shape {
    Shape {
        kind,
        color,
        opacity,
    }
}

fn plate(frame: Rect, radius: f64, color: Ink, opacity: f64) -> Shape {
    shape(Kind::Plate { frame, radius }, color, opacity)
}

fn outline(frame: Rect, radius: f64, dashed: bool, color: Ink, opacity: f64) -> Shape {
    let kind = Kind::Outline {
        frame,
        radius,
        dashed,
    };
    shape(kind, color, opacity)
}

/// The collection that somebody looks at stands out.
fn current(share: f64) -> f64 {
    0.35 + 0.65 * share
}

/// With a progress of 0, it is still at the start.
fn moved(start: Rect, end: Rect, progress: f64) -> Rect {
    let between = |start: f64, end: f64| start + (end - start) * progress;
    Rect::new(
        between(start.x, end.x),
        between(start.y, end.y),
        between(start.width, end.width),
        between(start.height, end.height),
    )
}

/// Around the same center.
fn scaled(frame: Rect, factor: f64) -> Rect {
    Rect::around(frame.center(), frame.width * factor, frame.height * factor)
}

fn square(x: f64, y: f64, size: f64) -> Rect {
    Rect::around(Point::new(x, y), size, size)
}

/// Places for apps next to each other, in the middle of the picture.
fn row(count: usize, y: f64) -> Vec<Rect> {
    row_of(count, y, 12.0, 4.0)
}

fn row_of(count: usize, y: f64, size: f64, gap: f64) -> Vec<Rect> {
    let middle = (count as f64 - 1.0) / 2.0;
    (0..count)
        .map(|index| {
            square(
                SIZE.0 / 2.0 + (index as f64 - middle) * (size + gap),
                y,
                size,
            )
        })
        .collect()
}

fn apps(frames: &[Rect], color: Ink, opacity: f64) -> Vec<Shape> {
    let frames = frames.iter();
    frames
        .map(|&frame| plate(frame, frame.width / 4.0, color, opacity))
        .collect()
}

fn search_field(text: &str, typed: f64, opacity: f64) -> Vec<Shape> {
    let frame = Rect::new(51.0, 1.0, 48.0, 15.0);
    let letters = (text.chars().count() as f64 * typed).round() as usize;
    let letters = text.chars().take(letters).collect();
    vec![
        plate(frame, 7.5, Ink::Text, 0.1 * opacity),
        shape(Kind::Text(letters, frame.center()), Ink::Text, opacity),
    ]
}

fn window(frame: Rect, color: Ink, opacity: f64) -> Vec<Shape> {
    let buttons = [4.0, 8.5, 13.0].map(|x| {
        let button = Rect::new(frame.x + x, frame.y + 4.0, 2.5, 2.5);
        plate(button, 1.25, color, opacity * opacity)
    });
    [
        plate(frame, 4.0, Ink::Panel, opacity),
        plate(frame, 4.0, color, 0.25 * opacity),
        outline(frame, 4.0, false, color, 0.9 * opacity),
    ]
    .into_iter()
    .chain(buttons)
    .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn numbers(shape: &Shape) -> Vec<f64> {
        let mut numbers = match &shape.kind {
            Kind::Plate { frame, radius } | Kind::Outline { frame, radius, .. } => {
                vec![frame.x, frame.y, frame.width, frame.height, *radius]
            }
            Kind::Line {
                start,
                end,
                progress,
            } => vec![start.x, start.y, end.x, end.y, progress * 100.0],
            Kind::Text(text, center) => vec![center.x, center.y, text.len() as f64 * 100.0],
        };
        numbers.push(shape.opacity * 100.0);
        numbers
    }

    /// How different two moments look.
    fn difference(first: &[Shape], second: &[Shape]) -> f64 {
        let first: Vec<_> = first.iter().map(numbers).collect();
        let second: Vec<_> = second.iter().map(numbers).collect();
        let is_alike = first.len() == second.len()
            && first
                .iter()
                .zip(&second)
                .all(|(first, second)| first.len() == second.len());
        if !is_alike {
            return f64::INFINITY;
        }
        let pairs = first.iter().flatten().zip(second.iter().flatten());
        pairs
            .map(|(first, second)| (first - second).abs())
            .fold(0.0, f64::max)
    }

    #[test]
    fn every_picture_shows_its_result_and_moves_smoothly() {
        let mut questions: Vec<Vec<Scene>> = Question::ALL
            .iter()
            .map(|question| {
                [true, false]
                    .map(|on| Scene::Answer(*question, on))
                    .to_vec()
            })
            .collect();
        questions.push(
            [true, false]
                .map(|per_collection| Scene::Windows { per_collection })
                .to_vec(),
        );
        let modes = [QuickMode::Separate, QuickMode::Merged, QuickMode::Hidden];
        questions.push(modes.map(Scene::Quick).to_vec());
        for answers in questions {
            for (index, scene) in answers.iter().enumerate() {
                let start = scene.shapes(0.0);
                let end = scene.shapes(scene.length());
                assert!(
                    difference(&start, &end) < 0.5,
                    "{scene:?} should end as it begins"
                );
                for other in &answers[..index] {
                    let other = other.shapes(0.0);
                    assert!(
                        difference(&start, &other) > 10.0,
                        "{scene:?} looks like another answer"
                    );
                }
                let mut last = start;
                for step in 1..=(scene.length() * 60.0) as usize {
                    let shapes = scene.shapes(step as f64 / 60.0);
                    assert!(
                        difference(&last, &shapes) <= 100.0,
                        "{scene:?} jumps in frame {step}"
                    );
                    for shape in &shapes {
                        if let Kind::Plate { frame, .. } = shape.kind {
                            let is_inside = frame.x >= 0.0
                                && frame.y >= 0.0
                                && frame.right() <= SIZE.0
                                && frame.bottom() <= SIZE.1;
                            assert!(is_inside, "{scene:?} leaves its picture: {frame:?}");
                        }
                    }
                    last = shapes;
                }
            }
        }
    }

    #[test]
    fn nothing_moves_while_a_picture_rests() {
        for scene in [
            Scene::Quick(QuickMode::Separate),
            Scene::Answer(Question::SearchesAllCollections, true),
            Scene::Answer(Question::StaysOnDesktop, false),
        ] {
            let (mut seconds, mut rested) = (0.0, 0.0);
            while seconds < scene.length() {
                let rest = scene.rest(seconds);
                for part in [0.5, 1.0] {
                    assert_eq!(scene.shapes(seconds), scene.shapes(seconds + rest * part));
                }
                rested += rest;
                seconds += rest.max(1.0 / 60.0);
            }
            assert!(
                rested > 1.0,
                "{scene:?} moves nearly all the time: {rested}"
            );
        }
    }
}
