//! Lets an area react to the pointer, but only while its page rests.
//!
//! While a page scrolls, something else comes below the pointer all the time. If all of it reacted, the
//! page would flicker, and each step would take longer.
use gpui::{
    App, Canvas, DispatchPhase, Global, Hitbox, HitboxBehavior, MouseExitEvent, MouseMoveEvent,
    Pixels, Point, ScrollEvent, Styled, Task, Window, canvas,
};
use std::cell::Cell;
use std::rc::Rc;
use std::time::Duration;

/// How many seconds a page rests between two parts of the same scrolling.
pub const PAUSE: f64 = 0.12;

/// What all areas know about the pointer.
#[derive(Default)]
struct Pointer {
    /// It has left the window. GPUI still remembers its last place there.
    is_gone: bool,
    /// As long as a page scrolls.
    scrolling: Option<Task<()>>,
}

impl Global for Pointer {}

/// The pointer is in the window, or has left it.
pub fn enter(is_there: bool, cx: &mut App) {
    cx.default_global::<Pointer>().is_gone = !is_there;
}

/// A page scrolls. Shortly after the last step, all areas look for the pointer again.
pub fn scroll(window: &Window, cx: &mut App) {
    let window = window.window_handle();
    let scrolling = cx.spawn(async move |cx| {
        let pause = Duration::from_secs_f64(PAUSE);
        cx.background_executor().timer(pause).await;
        cx.update(|cx| cx.default_global::<Pointer>().scrolling = None);
        let _ = window.update(cx, |_, window, _| window.refresh());
    });
    *cx.default_global() = Pointer {
        is_gone: false,
        scrolling: Some(scrolling),
    };
}

/// Tells whether the pointer is on the element around it, which needs an id.
pub fn pointed_at(tell: impl Fn(&bool, &mut Window, &mut App) + 'static) -> Canvas<Hitbox> {
    watch(false, move |place, window, cx| {
        tell(&place.is_some(), window, cx);
    })
}

/// The same, but it also tells each place of the pointer.
pub fn pointer_place(
    tell: impl Fn(&Option<Point<Pixels>>, &mut Window, &mut App) + 'static,
) -> Canvas<Hitbox> {
    watch(true, move |place, window, cx| tell(&place, window, cx))
}

fn watch(
    tells_places: bool,
    tell: impl Fn(Option<Point<Pixels>>, &mut Window, &mut App) + 'static,
) -> Canvas<Hitbox> {
    let area =
        |area, window: &mut Window, _: &mut App| window.insert_hitbox(area, HitboxBehavior::Normal);
    let listen = move |_, area: Hitbox, window: &mut Window, cx: &mut App| {
        let was_there = window.with_global_id("pointer".into(), |id, window| {
            window.with_element_state(id, |known: Option<Rc<Cell<bool>>>, _| {
                let known = known.unwrap_or_default();
                (known.clone(), known)
            })
        });
        let is_there = move |window: &Window, cx: &App| {
            let pointer = cx.try_global::<Pointer>();
            let rests = pointer.is_none_or(|it| !it.is_gone && it.scrolling.is_none());
            rests && area.is_hovered(window)
        };
        let known = was_there.clone();
        let tell = Rc::new(
            move |place: Option<Point<Pixels>>, window: &mut Window, cx: &mut App| {
                let is_new = known.replace(place.is_some()) != place.is_some();
                if is_new || tells_places && place.is_some() {
                    tell(place, window, cx);
                }
            },
        );
        // Something else can come below a pointer that rests.
        let place = is_there(window, cx).then(|| window.mouse_position());
        if place.is_some() != was_there.get() {
            let tell = tell.clone();
            window.defer(cx, move |window, cx| tell(place, window, cx));
        }
        let moved = tell.clone();
        window.on_mouse_event(move |event: &MouseMoveEvent, phase, window, cx| {
            let place = is_there(window, cx).then_some(event.position);
            // What the pointer leaves gets to know that before the next one does.
            if place.is_none() == (phase == DispatchPhase::Capture) {
                moved(place, window, cx);
            }
        });
        let gone = tell.clone();
        window.on_mouse_event(move |_: &MouseExitEvent, phase, window, cx| {
            if phase == DispatchPhase::Capture {
                gone(None, window, cx);
            }
        });
        window.on_mouse_event(move |_: &ScrollEvent, phase, window, cx| {
            if phase == DispatchPhase::Capture {
                tell(None, window, cx);
            }
        });
    };
    canvas(area, listen).absolute().inset_0()
}
