//! Questions that need an answer before anything happens. They look like those of macOS.
use super::Settings;
use super::menu::Action;
use super::widgets::{column, ring, row};
use crate::icons::own_icon;
use crate::overlay::text_width;
use crate::style::{BOLD, Palette, shadow};
use gpui::{
    AnyElement, Context, FocusHandle, FontWeight, KeyDownEvent, Role, SharedString, Window, div,
    prelude::*, px, rgb,
};
use std::rc::Rc;

const WIDTH: f32 = 260.0;
/// Space around the buttons.
const EDGE: f32 = 16.0;
/// Space between two buttons next to each other.
const GAP: f32 = 8.0;

pub struct Answer {
    name: SharedString,
    /// Nothing for people who change their mind.
    act: Option<Action>,
}

impl Answer {
    pub fn new(
        name: impl Into<SharedString>,
        act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
    ) -> Self {
        Self {
            name: name.into(),
            act: Some(Rc::new(act)),
        }
    }

    pub fn cancel() -> Self {
        Self {
            name: "Cancel".into(),
            act: None,
        }
    }
}

pub struct Dialog {
    title: SharedString,
    text: SharedString,
    /// The first one is the usual answer.
    answers: Vec<Answer>,
    /// The answer that was chosen with the keyboard.
    current: Option<usize>,
    focus: FocusHandle,
    /// What gets the focus back.
    opener: Option<FocusHandle>,
}

impl Settings {
    pub fn ask(
        &mut self,
        title: impl Into<SharedString>,
        text: impl Into<SharedString>,
        answers: Vec<Answer>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.bubble = None;
        let focus = cx.focus_handle();
        self.dialog = Some(Dialog {
            title: title.into(),
            text: text.into(),
            answers,
            current: None,
            focus: focus.clone(),
            opener: window.focused(cx),
        });
        focus.focus(window, cx);
        cx.notify();
    }

    /// Closes the question. Without an answer nothing happens.
    fn answer(&mut self, index: Option<usize>, window: &mut Window, cx: &mut Context<Self>) {
        let Some(dialog) = self.dialog.take() else {
            return;
        };
        let opener = dialog.opener.as_ref().unwrap_or(&self.focus);
        opener.focus(window, cx);
        let answer = index.and_then(|index| dialog.answers.get(index));
        if let Some(act) = answer.and_then(|answer| answer.act.as_ref()) {
            act(self, window, cx);
        }
        cx.notify();
    }

    fn dialog_key(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let Some(dialog) = &mut self.dialog else {
            return;
        };
        let key = &event.keystroke;
        if key.key == "q" && key.modifiers.control {
            return;
        }
        cx.stop_propagation();
        let count = dialog.answers.len();
        let step = |forward: bool| match (dialog.current, forward) {
            (None, true) => 0,
            (None, false) => count - 1,
            (Some(current), true) => (current + 1) % count,
            (Some(current), false) => (current + count - 1) % count,
        };
        let next = match key.key.as_str() {
            "enter" | "space" => {
                let current = dialog.current.unwrap_or(0);
                return self.answer(Some(current), window, cx);
            }
            "escape" => return self.answer(None, window, cx),
            "tab" => step(!key.modifiers.shift),
            "down" | "right" => step(true),
            "up" | "left" => step(false),
            _ => return,
        };
        dialog.current = Some(next);
        cx.notify();
    }

    /// Covers the window, so that nothing else can be used before there is an answer.
    pub fn dialog(&self, window: &Window, cx: &Context<Self>) -> Option<AnyElement> {
        let dialog = self.dialog.as_ref()?;
        let p = self.palette;
        let room = (WIDTH - 2.0 * EDGE - GAP) / 2.0 - 20.0;
        let fits =
            |answer: &Answer| text_width(window, &answer.name, 13.0, FontWeight::NORMAL) <= room;
        let beside = dialog.answers.len() == 2 && dialog.answers.iter().all(fits);
        let button = |index: usize| {
            let main = index == 0;
            let answer = &dialog.answers[index];
            let current = dialog.current == Some(index);
            div()
                .id(("answer", index))
                .role(Role::Button)
                .aria_label(answer.name.clone())
                .when(current, |button| button.aria_active_descendant())
                .flex()
                .items_center()
                .justify_center()
                .h(px(28.0))
                .rounded(px(14.0))
                .bg(if main { p.accent } else { p.button })
                .when(main, |button| button.text_color(rgb(0xffffff)))
                .hover(move |style| {
                    style.bg(if main {
                        p.accent.alpha(0.88)
                    } else {
                        p.ink(0.13)
                    })
                })
                .when(current, |button| button.shadow(focus_ring(main, p)))
                .on_click(cx.listener(move |me, _, window, cx| {
                    me.answer(Some(index), window, cx);
                }))
                .child(answer.name.clone())
        };
        let buttons = if beside {
            row()
                .gap(px(GAP))
                .children([1, 0].map(|index| button(index).flex_1()))
        } else {
            column()
                .gap(px(6.0))
                .children((0..dialog.answers.len()).map(button))
        };
        let words = |text: &SharedString| div().px(px(4.0)).child(text.clone());
        let panel = column()
            .id("question")
            .role(Role::AlertDialog)
            .aria_label(format!("{} {}", dialog.title, dialog.text))
            .track_focus(&dialog.focus)
            .on_key_down(cx.listener(|me, event, window, cx| me.dialog_key(event, window, cx)))
            .occlude()
            .w(px(WIDTH))
            .p(px(EDGE))
            .pt(px(20.0))
            .rounded(px(26.0))
            .bg(p.menu)
            .shadow(vec![shadow(12.0, 36.0), shadow(0.0, 1.5)])
            .child(div().pl(px(4.0)).child(own_icon(64.0)))
            .child(words(&dialog.title).pt(px(16.0)).font_weight(BOLD))
            .child(words(&dialog.text).pt(px(10.0)))
            .child(buttons.pt(px(16.0)));
        Some(
            div()
                .id("question-backdrop")
                .absolute()
                .inset_0()
                .occlude()
                .flex()
                .items_center()
                .justify_center()
                .bg(rgb(0).alpha(if p.dark { 0.35 } else { 0.16 }))
                .child(panel)
                .into_any_element(),
        )
    }
}

fn focus_ring(main: bool, p: Palette) -> Vec<gpui::BoxShadow> {
    let color = if main {
        rgb(0xffffff).alpha(0.75)
    } else {
        p.accent
    };
    ring(color, 2.0)
}
