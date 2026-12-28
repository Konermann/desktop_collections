//! Lets a page glide if somebody turns the wheel of a mouse. Each of its steps would be a jump otherwise.
//! A touchpad already sends small steps.
use crate::motion::Soft;
use crate::settings::geometry::Point;
use gpui::{
    App, Pixels, PlatformInput, ScrollDelta, ScrollEvent, ScrollSource, TouchPhase, Window, point,
    px,
};
use std::cell::RefCell;
use std::rc::Rc;
use std::time::Instant;

/// How many seconds a page needs until it is almost there.
const TIME: f64 = 0.3;
/// After a break, nothing should jump.
const LONGEST_STEP: f64 = 1.0 / 30.0;
/// Nobody would see the rest of the way, in points.
const SHORT: f64 = 0.2;

/// What the wheel does in one window.
#[derive(Default)]
pub struct Wheel {
    /// How far the page still has to go.
    way: Soft<Point>,
    /// As long as it moves.
    last_step: Option<Instant>,
}

/// Keeps the step of a wheel from the page, which then goes there in the next pictures. `line` is the height
/// of one line of text.
pub fn turn(
    wheel: &Rc<RefCell<Wheel>>,
    step: &ScrollEvent,
    line: Pixels,
    window: &Window,
    cx: &mut App,
) {
    let ScrollDelta::Lines(lines) = step.delta else {
        return;
    };
    if cx.reduce_motion() {
        return;
    }
    cx.stop_propagation();
    let mut turned = wheel.borrow_mut();
    turned.add(Point::new(lines.x.into(), lines.y.into()) * line.into());
    if turned.last_step.is_none() {
        turned.last_step = Some(Instant::now());
        glide(wheel.clone(), window);
    }
}

fn glide(wheel: Rc<RefCell<Wheel>>, window: &Window) {
    window.on_next_frame(move |window, cx| {
        let step = wheel.borrow_mut().step(Instant::now());
        let event = ScrollEvent {
            position: window.mouse_position(),
            delta: ScrollDelta::Pixels(point(px(step.x as f32), px(step.y as f32))),
            modifiers: window.modifiers(),
            touch_phase: TouchPhase::Moved,
            source: ScrollSource::Pointer,
        };
        window.dispatch_event(PlatformInput::Scroll(event), cx);
        let goes_on = wheel.borrow().last_step.is_some();
        if goes_on {
            glide(wheel, window);
        }
    });
}

impl Wheel {
    fn add(&mut self, way: Point) {
        // Somebody who turns back does not want the rest anymore.
        if self.way.value.dot(way) < 0.0 {
            self.way = Soft::default();
        }
        self.way.value += way;
    }

    /// How far the page goes with the next picture.
    fn step(&mut self, now: Instant) -> Point {
        let past = self
            .last_step
            .map_or(0.0, |last| (now - last).as_secs_f64());
        let before = self.way.value;
        let end = Point::default();
        let goes_on = self.way.approach(end, TIME, past.min(LONGEST_STEP), SHORT);
        self.last_step = goes_on.then_some(now);
        before - self.way.value
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn a_page_glides_with_the_wheel() {
        let mut now = Instant::now();
        let mut wheel = Wheel {
            last_step: Some(now),
            ..Wheel::default()
        };
        let mut place = 0.0;
        let mut steps = Vec::new();
        let mut play = |wheel: &mut Wheel, place: &mut f64, pictures: usize| {
            for _ in 0..pictures {
                now += Duration::from_secs_f64(1.0 / 120.0);
                let step = wheel.step(now).y;
                *place += step;
                steps.push(step);
            }
        };
        wheel.add(Point::new(0.0, -48.0));
        play(&mut wheel, &mut place, 12);
        assert!(place < -10.0 && place > -40.0, "{place}");
        // The next step comes on the way there.
        wheel.add(Point::new(0.0, -48.0));
        play(&mut wheel, &mut place, 120);
        assert!((place + 96.0).abs() < 0.001 && wheel.last_step.is_none());
        // It starts slowly, and no picture jumps.
        assert!(steps[0] > -1.0, "{steps:?}");
        assert!(steps.iter().all(|step| (-7.0..=0.0).contains(step)));
    }

    #[test]
    fn who_turns_back_goes_back_at_once() {
        let now = Instant::now();
        let mut wheel = Wheel {
            last_step: Some(now),
            ..Wheel::default()
        };
        wheel.add(Point::new(0.0, -480.0));
        wheel.step(now + Duration::from_millis(16));
        wheel.add(Point::new(0.0, 48.0));
        assert_eq!(wheel.way, Soft::new(Point::new(0.0, 48.0)));
        assert!(wheel.step(now + Duration::from_millis(32)).y > 0.0);
    }
}
