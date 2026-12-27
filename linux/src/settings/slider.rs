//! A slider with two handles, for the smallest and the largest size of icons.
use super::Settings;
use super::widgets::{Help, INSET, follow_focus, row};
use crate::platform::OptionValue;
use gpui::{
    Bounds, Context, DispatchPhase, Div, FontFeatures, KeyDownEvent, MouseButton, MouseDownEvent,
    MouseMoveEvent, MouseUpEvent, Pixels, Role, SharedString, canvas, div, prelude::*, px,
    relative, rgb,
};
use std::cell::Cell;
use std::rc::Rc;
use std::sync::Arc;

const STEPS_PER_UNIT: f32 = 20.0;
const LARGEST: f32 = 3.0;
const HEIGHT: f32 = 30.0;
const HANDLE: f32 = 17.0;
/// Space between the end of the slider and its track.
const EDGE: f32 = 9.0;

/// What a slider changes. All sizes are relative to the usual one.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Sizes {
    /// Of apps that the user rarely or often opens.
    Usage,
    /// For the space on the display.
    Fit,
}

impl Sizes {
    fn smallest(self) -> f32 {
        match self {
            Self::Usage => 0.1,
            Self::Fit => 0.5,
        }
    }

    fn keys(self) -> [&'static str; 2] {
        match self {
            Self::Usage => ["usageMin", "usageMax"],
            Self::Fit => ["fitMin", "fitMax"],
        }
    }

    fn name(self) -> &'static str {
        match self {
            Self::Usage => "Icon sizes for rarely and often used apps",
            Self::Fit => "Smallest and largest icon size for the available space",
        }
    }

    fn names(self) -> [&'static str; 2] {
        match self {
            Self::Usage => [
                "Icon size of rarely used apps",
                "Icon size of often used apps",
            ],
            Self::Fit => ["Smallest icon size", "Largest icon size"],
        }
    }

    /// The place on the track, from 0 to 1.
    fn position(self, value: f32) -> f32 {
        (value - self.smallest()) / (LARGEST - self.smallest())
    }

    fn value(self, position: f32) -> f32 {
        self.smallest() + position * (LARGEST - self.smallest())
    }

    /// Rounds to a step. The smaller size stays below the usual one and the larger above it.
    fn constrain(self, side: usize, value: f32) -> f32 {
        let value = (value * STEPS_PER_UNIT).round() / STEPS_PER_UNIT;
        if side == 0 {
            value.clamp(self.smallest(), 1.0)
        } else {
            value.clamp(1.0, LARGEST)
        }
    }
}

/// The handle that is closest to a value. If both have the same place, only one can go there.
fn closest(range: [f32; 2], value: f32) -> usize {
    let [low, high] = range.map(|edge| (edge - value).abs());
    if low == high {
        usize::from(value > 1.0)
    } else {
        usize::from(high < low)
    }
}

/// A handle on its way.
pub struct SliderDrag {
    sizes: Sizes,
    side: usize,
    range: [f32; 2],
    track: Bounds<Pixels>,
}

impl Settings {
    fn range(&mut self, sizes: Sizes) -> &mut [f32; 2] {
        match sizes {
            Sizes::Usage => &mut self.data.options.usage_range,
            Sizes::Fit => &mut self.data.options.fit_range,
        }
    }

    /// New data from the controller must not take the handle away from the pointer.
    pub fn keep_drag(&mut self) {
        if let Some((sizes, range)) = self.drag.as_ref().map(|drag| (drag.sizes, drag.range)) {
            *self.range(sizes) = range;
        }
    }

    /// Shows another size at once. The controller only learns about the last one.
    fn move_handle(&mut self, sizes: Sizes, side: usize, value: f32, cx: &mut Context<Self>) {
        let value = sizes.constrain(side, value);
        let range = self.range(sizes);
        if range[side] == value {
            return;
        }
        range[side] = value;
        let range = *range;
        if let Some(drag) = &mut self.drag {
            drag.range = range;
        }
        let options = &self.data.options;
        self.preview
            .update(cx, |preview, cx| preview.set_options(options, cx));
        cx.notify();
    }

    fn save_handle(&mut self, sizes: Sizes, side: usize) {
        let value = self.range(sizes)[side];
        self.set_option(sizes.keys()[side], OptionValue::Float(value));
    }

    fn drag_handle(&mut self, x: Pixels, cx: &mut Context<Self>) {
        if let Some(drag) = &self.drag {
            let (sizes, side) = (drag.sizes, drag.side);
            let width = f32::from(drag.track.size.width).max(1.0);
            let position = f32::from(x - drag.track.left()) / width;
            self.move_handle(sizes, side, sizes.value(position), cx);
        }
    }

    fn drop_handle(&mut self, cx: &mut Context<Self>) {
        if let Some(drag) = self.drag.take() {
            self.save_handle(drag.sizes, drag.side);
            cx.notify();
        }
    }

    pub fn size_slider(
        &self,
        sizes: Sizes,
        range: [f32; 2],
        enabled: bool,
        cx: &Context<Self>,
    ) -> Div {
        let p = self.palette;
        let place = Rc::new(Cell::new(Bounds::<Pixels>::default()));
        let measured = place.clone();
        let dragged = self.drag.as_ref().is_some_and(|drag| drag.sizes == sizes);
        let me = cx.entity();
        // The pointer can leave the slider without letting go.
        let follow = canvas(
            move |bounds, _, _| measured.set(bounds),
            move |_, (), window, _| {
                if !dragged {
                    return;
                }
                let moved = me.clone();
                window.on_mouse_event(move |event: &MouseMoveEvent, phase, _, cx| {
                    if phase == DispatchPhase::Capture {
                        moved.update(cx, |me, cx| me.drag_handle(event.position.x, cx));
                    }
                });
                window.on_mouse_event(move |event: &MouseUpEvent, phase, _, cx| {
                    if phase == DispatchPhase::Capture && event.button == MouseButton::Left {
                        me.update(cx, |me, cx| me.drop_handle(cx));
                    }
                });
            },
        );
        let [low, high] = range.map(|value| sizes.position(value));
        let line = |from: f32, to: f32| {
            div()
                .absolute()
                .top(px((HEIGHT - 4.0) / 2.0))
                .h(px(4.0))
                .left(relative(from))
                .w(relative(to - from))
                .rounded(px(2.0))
        };
        let handle = |side: usize| {
            let value = range[side];
            let focus = &self.handles[sizes as usize][side];
            let handle = div()
                .id(sizes.keys()[side])
                .role(Role::Slider)
                .aria_label(sizes.names()[side])
                .aria_numeric_value(f64::from(value * 100.0))
                .aria_min_numeric_value(f64::from(sizes.smallest() * 100.0))
                .aria_max_numeric_value(f64::from(LARGEST * 100.0))
                .aria_value(percent(value))
                .absolute()
                .left(relative(sizes.position(value)))
                .ml(px(-HANDLE / 2.0))
                .top(px((HEIGHT - HANDLE) / 2.0))
                .size(px(HANDLE))
                .rounded(px(HANDLE / 2.0))
                .border_1()
                .border_color(if enabled { p.accent } else { p.tertiary })
                .bg(rgb(0xffffff))
                .when(enabled, |handle| {
                    handle
                        .track_focus(focus)
                        .tab_index(0)
                        .focus_visible(|style| style.border_3())
                        .on_key_down(cx.listener(move |me, event: &KeyDownEvent, _, cx| {
                            let step = match event.keystroke.key.as_str() {
                                "left" | "down" => -1.0,
                                "right" | "up" => 1.0,
                                _ => return,
                            };
                            let value = me.range(sizes)[side] + step / STEPS_PER_UNIT;
                            me.move_handle(sizes, side, value, cx);
                            me.save_handle(sizes, side);
                            cx.stop_propagation();
                        }))
                });
            follow_focus(handle, Help::None, cx).0
        };
        let track = div()
            .absolute()
            .left(px(EDGE))
            .right(px(EDGE))
            .top_0()
            .bottom_0()
            .child(follow.absolute().inset_0())
            .child(line(0.0, 1.0).bg(p.track))
            .child(line(low, high).bg(p.accent.alpha(if enabled { 0.9 } else { 0.35 })))
            .child(
                div()
                    .absolute()
                    .left(relative(sizes.position(1.0)))
                    .top(px((HEIGHT - 12.0) / 2.0))
                    .w(px(1.0))
                    .h(px(12.0))
                    .bg(p.secondary.opacity(0.55)),
            )
            .children([0, 1].map(handle));
        let slider = div()
            .id(SharedString::from(format!("{}-slider", sizes.keys()[0])))
            .role(Role::Group)
            .aria_label(sizes.name())
            .relative()
            .flex_1()
            .h(px(HEIGHT))
            .when(enabled, |slider| {
                slider.on_mouse_down(
                    MouseButton::Left,
                    cx.listener(move |me, event: &MouseDownEvent, window, cx| {
                        let track = place.get();
                        let width = f32::from(track.size.width).max(1.0);
                        let position = f32::from(event.position.x - track.left()) / width;
                        let range = *me.range(sizes);
                        let side = closest(range, sizes.value(position));
                        me.drag = Some(SliderDrag {
                            sizes,
                            side,
                            range,
                            track,
                        });
                        me.handles[sizes as usize][side].focus(window, cx);
                        me.drag_handle(event.position.x, cx);
                        window.prevent_default();
                        cx.stop_propagation();
                        cx.notify();
                    }),
                )
            })
            .child(track);
        row()
            .gap(px(12.0))
            .px(px(INSET))
            .pb(px(8.0))
            .when(!enabled, |row| row.opacity(0.5))
            .child(slider)
            .child(
                div()
                    .w(px(104.0))
                    .flex_shrink_0()
                    .text_right()
                    .text_color(p.secondary)
                    .font_features(even_digits())
                    .child(format!("{} to {}", percent(range[0]), percent(range[1]))),
            )
    }
}

fn percent(value: f32) -> String {
    format!("{:.0}%", value * 100.0)
}

/// Digits of the same width, so that a number does not jump while it changes.
pub fn even_digits() -> FontFeatures {
    FontFeatures(Arc::new(vec![("tnum".to_owned(), 1)]))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn handles_stay_on_their_side() {
        assert_eq!(Sizes::Usage.constrain(0, 0.777), 0.8);
        assert_eq!(Sizes::Usage.constrain(0, 1.4), 1.0);
        assert_eq!(Sizes::Usage.constrain(0, -2.0), 0.1);
        assert_eq!(Sizes::Fit.constrain(0, -2.0), 0.5);
        assert_eq!(Sizes::Fit.constrain(1, 0.2), 1.0);
        assert_eq!(Sizes::Fit.constrain(1, 9.0), 3.0);
        // The ends of the track belong to the smallest and the largest size.
        for sizes in [Sizes::Usage, Sizes::Fit] {
            assert_eq!(sizes.value(0.0), sizes.smallest());
            assert!((sizes.position(LARGEST) - 1.0).abs() < 0.001);
        }
    }

    #[test]
    fn the_pointer_takes_the_closest_handle() {
        assert_eq!(closest([0.5, 2.0], 0.9), 0);
        assert_eq!(closest([0.5, 2.0], 1.5), 1);
        // Both are at the usual size.
        assert_eq!(closest([1.0, 1.0], 0.8), 0);
        assert_eq!(closest([1.0, 1.0], 1.2), 1);
    }
}
