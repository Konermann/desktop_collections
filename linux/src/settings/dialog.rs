//! Questions that need an answer before anything happens. They look like those of macOS.
use super::Settings;
use super::icons::{gone, kept};
use super::lively::{Cover, Id, Mark, mark};
use super::menu::Action;
use super::text_field::{TextField, TextFieldEvent, TextFieldOptions};
use super::widgets::{BUTTON, LIGHTER, column, lively, note, ring, row};
use crate::icons::own_icon;
use crate::overlay::text_width;
use crate::style::{BOLD, MEDIUM, Palette, shadow};
use gpui::{
    AnyElement, Context, Div, Entity, FocusHandle, Focusable, FontWeight, KeyDownEvent, Role,
    SharedString, Window, div, prelude::*, px, rgb,
};
use std::rc::Rc;

const WIDTH: f32 = 260.0;
/// A question about losses has whole sentences next to its symbols.
const LIST_WIDTH: f32 = 340.0;
/// Space around the buttons.
const EDGE: f32 = 16.0;
const LIST_EDGE: f32 = 20.0;
/// Space between two buttons next to each other.
const GAP: f32 = 8.0;

struct Answer {
    name: SharedString,
    /// Nothing for people who change their mind.
    act: Option<Action>,
}

pub struct Question {
    title: SharedString,
    text: SharedString,
    /// What goes for good. The answers of such a question are red, and Enter alone chooses none of
    /// them.
    losses: Vec<SharedString>,
    /// What stays, so that nobody has to fear for it.
    keeps: Vec<SharedString>,
    /// What somebody has to type first. Only for the biggest losses.
    word: Option<&'static str>,
    /// The first one is the usual answer.
    answers: Vec<Answer>,
}

impl Question {
    pub fn new(title: impl Into<SharedString>) -> Self {
        Self {
            title: title.into(),
            text: SharedString::default(),
            losses: Vec::new(),
            keeps: Vec::new(),
            word: None,
            answers: Vec::new(),
        }
    }

    pub fn text(self, text: impl Into<SharedString>) -> Self {
        Self {
            text: text.into(),
            ..self
        }
    }

    pub fn loses(mut self, lines: impl IntoIterator<Item = impl Into<SharedString>>) -> Self {
        self.losses.extend(lines.into_iter().map(Into::into));
        self
    }

    pub fn keeps(mut self, lines: impl IntoIterator<Item = impl Into<SharedString>>) -> Self {
        self.keeps.extend(lines.into_iter().map(Into::into));
        self
    }

    pub fn needs_word(self, word: &'static str) -> Self {
        Self {
            word: Some(word),
            ..self
        }
    }

    pub fn answer(
        mut self,
        name: impl Into<SharedString>,
        act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
    ) -> Self {
        self.answers.push(Answer {
            name: name.into(),
            act: Some(Rc::new(act)),
        });
        self
    }

    pub fn or_cancel(mut self) -> Self {
        self.answers.push(Answer {
            name: "Cancel".into(),
            act: None,
        });
        self
    }

    fn is_dangerous(&self) -> bool {
        !self.losses.is_empty()
    }

    /// Whether an answer still waits for the word.
    fn is_locked(&self, index: usize, typed: &str) -> bool {
        self.answers[index].act.is_some()
            && self
                .word
                .is_some_and(|word| typed.trim().to_lowercase() != word)
    }

    /// Where Tab and the arrow keys go, in the order in which people see it. Nothing stands for the
    /// field. The red button never comes first.
    fn stops(&self, typed: &str) -> Vec<Option<usize>> {
        let field = self.word.map(|_| None);
        let mut answers: Vec<usize> = (0..self.answers.len())
            .filter(|index| !self.is_locked(*index, typed))
            .collect();
        if self.is_dangerous() && self.answers.len() == 2 {
            answers.reverse();
        }
        field
            .into_iter()
            .chain(answers.into_iter().map(Some))
            .collect()
    }

    /// Everything for people who cannot see the symbols.
    fn spoken(&self) -> String {
        let list = |name: &str, lines: &[SharedString]| match lines {
            [] => String::new(),
            lines => format!(" {name}: {}.", lines.join("; ")),
        };
        let (losses, keeps) = (list("Goes", &self.losses), list("Stays", &self.keeps));
        format!("{} {}{losses}{keeps}", self.title, self.text)
    }
}

pub struct Dialog {
    question: Question,
    field: Option<Entity<TextField>>,
    typed: String,
    /// The answer that was chosen with the keyboard.
    current: Option<usize>,
    focus: FocusHandle,
    /// What gets the focus back.
    opener: Option<FocusHandle>,
}

impl Settings {
    pub fn ask(&mut self, question: Question, window: &mut Window, cx: &mut Context<Self>) {
        self.tip = None;
        let opener = window.focused(cx);
        let focus = cx.focus_handle();
        focus.focus(window, cx);
        let field = question
            .word
            .map(|word| self.field_for_word(word, window, cx));
        self.dialog = Some(Dialog {
            question,
            field,
            typed: String::new(),
            current: None,
            focus,
            opener,
        });
        cx.notify();
    }

    fn field_for_word(
        &self,
        word: &'static str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Entity<TextField> {
        let options = TextFieldOptions {
            live: true,
            ..TextFieldOptions::default()
        };
        let caption = format!("Type {word} to confirm");
        let p = self.palette;
        let field = cx.new(|cx| TextField::new("", caption, word, options, p, window, cx));
        cx.subscribe(&field, |me, _, event, cx| {
            if let (TextFieldEvent::Change(text), Some(dialog)) = (event, &mut me.dialog) {
                dialog.typed.clone_from(text);
                cx.notify();
            }
        })
        .detach();
        field.update(cx, |field, cx| field.focus_and_select_all("", window, cx));
        field
    }

    /// Closes the question. Without an answer nothing happens.
    fn answer(&mut self, index: Option<usize>, window: &mut Window, cx: &mut Context<Self>) {
        let Some(dialog) = self.dialog.take() else {
            return;
        };
        let opener = dialog.opener.as_ref().unwrap_or(&self.focus);
        opener.focus(window, cx);
        let answer = index
            .filter(|index| !dialog.question.is_locked(*index, &dialog.typed))
            .and_then(|index| dialog.question.answers.get(index));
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
        let is_typing = !dialog.focus.is_focused(window);
        if is_typing {
            dialog.current = None;
        }
        let question = &dialog.question;
        let step = |forward: bool| {
            let stops = question.stops(&dialog.typed);
            let count = stops.len();
            let at = stops.iter().position(|stop| *stop == dialog.current);
            stops[match (at, forward) {
                (None, true) => 0,
                (None, false) => count - 1,
                (Some(at), true) => (at + 1) % count,
                (Some(at), false) => (at + count - 1) % count,
            }]
        };
        let next = match key.key.as_str() {
            "enter" | "space" if !is_typing || key.key == "enter" => {
                cx.stop_propagation();
                // Nobody deletes something only by pressing Enter once more.
                let usual = (is_typing || !question.is_dangerous()).then_some(0);
                let chosen = dialog.current.or(usual);
                let chosen = chosen.filter(|index| !question.is_locked(*index, &dialog.typed));
                if chosen.is_some() {
                    self.answer(chosen, window, cx);
                }
                return;
            }
            "tab" => step(!key.modifiers.shift),
            "down" | "right" if !is_typing => step(true),
            "up" | "left" if !is_typing => step(false),
            _ if is_typing => return,
            _ => return cx.stop_propagation(),
        };
        cx.stop_propagation();
        dialog.current = next;
        match (&dialog.field, next) {
            (Some(field), None) => field.focus_handle(cx).focus(window, cx),
            _ => dialog.focus.clone().focus(window, cx),
        }
        cx.notify();
    }

    fn answer_button(&self, dialog: &Dialog, index: usize, cx: &Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let question = &dialog.question;
        let answer = &question.answers[index];
        let locked = question.is_locked(index, &dialog.typed);
        let current = dialog.current == Some(index);
        let dangerous = question.is_dangerous();
        let white = rgb(0xffffff);
        let (color, over, strong) = match (dangerous, answer.act.is_some(), index) {
            (true, true, _) => (p.danger, white.alpha(LIGHTER), true),
            (false, _, 0) => (p.accent, white.alpha(LIGHTER), true),
            _ => (p.button, p.accent.alpha(BUTTON), false),
        };
        let (height, radius) = if dangerous { (32.0, 8.0) } else { (28.0, 14.0) };
        div()
            .id(("answer", index))
            .role(Role::Button)
            .aria_label(answer.name.clone())
            .when(current, |button| button.aria_active_descendant())
            .relative()
            .flex()
            .items_center()
            .justify_center()
            .h(px(height))
            .rounded(px(radius))
            .bg(color)
            .when(dangerous, |button| button.font_weight(MEDIUM))
            .when(strong, |button| button.text_color(white))
            .when(current, |button| button.shadow(focus_ring(strong, p)))
            .when(locked, |button| button.opacity(0.4))
            .when(!locked, |button| {
                let button = lively(button, Id::new(("answer", index)), radius, over);
                button.on_click(cx.listener(move |me, _, window, cx| {
                    me.answer(Some(index), window, cx);
                }))
            })
            .child(answer.name.clone())
    }

    /// What goes and what stays.
    fn losses(&self, dialog: &Dialog) -> Div {
        let p = self.palette;
        let question = &dialog.question;
        let line = |badge: AnyElement, text: &SharedString| {
            row()
                .items_start()
                .gap(px(8.0))
                .child(div().pt(px(1.0)).child(badge))
                .child(div().flex_1().min_w_0().child(text.clone()))
        };
        let losses = question.losses.iter();
        let keeps = question.keeps.iter();
        let lines = column()
            .gap(px(9.0))
            .children(
                losses.map(|text| line(gone(p.red_text, p.menu, 14.0).into_any_element(), text)),
            )
            .children(keeps.map(|text| line(kept(p.green, p.menu, 14.0).into_any_element(), text)));
        let title = div()
            .text_size(px(15.0))
            .line_height(px(19.0))
            .font_weight(BOLD)
            .child(question.title.clone());
        let word = question
            .word
            .zip(dialog.field.clone())
            .map(|(word, field)| {
                let about = row()
                    .child("Type ")
                    .child(div().font_weight(BOLD).child(word))
                    .child(" to confirm.");
                column().gap(px(6.0)).child(about).child(field)
            });
        let text = Some(&question.text).filter(|text| !text.is_empty());
        column()
            .gap(px(16.0))
            .child(title)
            .child(lines)
            .children(text.map(|text| note(text.clone(), p)))
            .children(word)
    }

    /// Covers the window, so that nothing else can be used before there is an answer.
    pub fn dialog(&self, window: &Window, cx: &Context<Self>) -> Option<AnyElement> {
        let dialog = self.dialog.as_ref()?;
        let p = self.palette;
        let question = &dialog.question;
        let dangerous = question.is_dangerous();
        let count = question.answers.len();
        let room = (WIDTH - 2.0 * EDGE - GAP) / 2.0 - 20.0;
        let fits =
            |answer: &Answer| text_width(window, &answer.name, 13.0, FontWeight::NORMAL) <= room;
        let beside = count == 2 && (dangerous || question.answers.iter().all(fits));
        let button = |index: usize| self.answer_button(dialog, index, cx);
        let buttons = if beside {
            let places = [1, 0].map(|index| div().flex_1().child(button(index)));
            row().gap(px(GAP)).children(places)
        } else {
            column()
                .gap(px(if dangerous { GAP } else { 6.0 }))
                .children((0..count).map(button))
        };
        let words = |text: &SharedString| div().px(px(4.0)).child(text.clone());
        let panel = column()
            .id("question")
            .role(Role::AlertDialog)
            .aria_label(question.spoken())
            .track_focus(&dialog.focus)
            .capture_key_down(cx.listener(|me, event: &KeyDownEvent, window, cx| {
                // Before the text field, which would only delete the word.
                if event.keystroke.key == "escape" {
                    cx.stop_propagation();
                    me.answer(None, window, cx);
                }
            }))
            .on_key_down(cx.listener(|me, event, window, cx| me.dialog_key(event, window, cx)))
            .occlude()
            .rounded(px(26.0))
            .bg(p.menu)
            .shadow(vec![shadow(12.0, 36.0), shadow(0.0, 1.5)]);
        let panel = if dangerous {
            panel
                .w(px(LIST_WIDTH))
                .p(px(LIST_EDGE))
                .child(self.losses(dialog))
        } else {
            panel
                .w(px(WIDTH))
                .p(px(EDGE))
                .pt(px(20.0))
                .child(div().pl(px(4.0)).child(own_icon(64.0)))
                .child(words(&question.title).pt(px(16.0)).font_weight(BOLD))
                .child(words(&question.text).pt(px(10.0)))
        };
        let arriving = |name: SharedString, from: f32| {
            let id = Id::new(name);
            mark(Mark::Arriving { id, from })
        };
        let panel = div()
            .relative()
            .child(arriving(question.title.clone(), 8.0))
            .child(panel.child(buttons.pt(px(16.0))));
        let backdrop = div()
            .id("question-backdrop")
            .size_full()
            .occlude()
            .flex()
            .items_center()
            .justify_center()
            .bg(rgb(0).alpha(if p.dark { 0.35 } else { 0.16 }))
            .child(panel);
        Some(
            div()
                .absolute()
                .inset_0()
                .child(mark(Mark::Cover(Cover::Alone)))
                .child(arriving("question".into(), 0.0))
                .child(backdrop)
                .into_any_element(),
        )
    }
}

fn focus_ring(strong: bool, p: Palette) -> Vec<gpui::BoxShadow> {
    let color = if strong {
        rgb(0xffffff).alpha(0.75)
    } else {
        p.accent
    };
    ring(color, 2.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn reset() -> Question {
        Question::new("Start all over again?")
            .loses(["Your collections"])
            .keeps(["Your windows"])
            .needs_word("reset")
            .answer("Factory Reset", |_, _, _| {})
            .or_cancel()
    }

    #[test]
    fn the_biggest_losses_need_a_word() {
        let question = reset();
        for typed in ["", "res", "resett"] {
            assert!(question.is_locked(0, typed), "{typed}");
        }
        for typed in ["reset", " Reset "] {
            assert!(!question.is_locked(0, typed), "{typed}");
        }
        assert!(!question.is_locked(1, ""), "Cancel always works");
    }

    #[test]
    fn the_red_button_never_comes_first() {
        let question = reset();
        assert_eq!(question.stops(""), [None, Some(1)]);
        assert_eq!(question.stops("reset"), [None, Some(1), Some(0)]);
        let harmless = Question::new("Add a desktop?")
            .answer("Add Desktop", |_, _, _| {})
            .or_cancel();
        assert_eq!(harmless.stops(""), [Some(0), Some(1)]);
    }

    #[test]
    fn everybody_gets_to_know_what_goes_and_what_stays() {
        assert_eq!(
            reset().spoken(),
            "Start all over again?  Goes: Your collections. Stays: Your windows."
        );
    }
}
