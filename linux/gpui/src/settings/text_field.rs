use crate::style::Palette;
use gpui::{
    App, Bounds, ClipboardItem, ContentMask, Context, CursorStyle, DispatchPhase, Element,
    ElementId, ElementInputHandler, Entity, EntityInputHandler, EventEmitter, FocusHandle,
    Focusable, GlobalElementId, KeyDownEvent, LayoutId, MouseButton, MouseDownEvent,
    MouseMoveEvent, MouseUpEvent, PaintQuad, Pixels, Point, Role, ShapedLine, SharedString, Style,
    Subscription, Task, TextAlign, TextRun, UTF16Selection, UnderlineStyle, Window, div, fill,
    point, prelude::*, px, relative, size,
};
use std::ops::Range;
use std::time::Duration;
use unicode_segmentation::UnicodeSegmentation;

const MAX_LENGTH: usize = 255;
const MAX_HISTORY: usize = 64;
const BLINK_INTERVAL: Duration = Duration::from_millis(530);

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TextFieldEvent {
    Change(String),
    Submit(String),
    Cancel,
}

#[derive(Clone)]
struct Snapshot {
    content: String,
    selected: Range<usize>,
    reversed: bool,
}

pub struct TextField {
    focus_handle: FocusHandle,
    content: String,
    baseline: String,
    placeholder: SharedString,
    caption: SharedString,
    tooltip_text: Option<SharedString>,
    palette: Palette,
    live: bool,
    compact: bool,
    submit_on_blur: bool,
    selected_range: Range<usize>,
    selection_reversed: bool,
    marked_range: Option<Range<usize>>,
    last_layout: Option<ShapedLine>,
    last_bounds: Option<Bounds<Pixels>>,
    scroll_offset: Pixels,
    is_selecting: bool,
    cursor_visible: bool,
    dirty: bool,
    undo_stack: Vec<Snapshot>,
    redo_stack: Vec<Snapshot>,
    blink_task: Option<Task<()>>,
    _focus_sub: Subscription,
    _blur_sub: Subscription,
}

impl EventEmitter<TextFieldEvent> for TextField {}

impl Focusable for TextField {
    fn focus_handle(&self, _: &App) -> FocusHandle {
        self.focus_handle.clone()
    }
}

#[derive(Clone, Copy, Default)]
pub struct TextFieldOptions {
    pub live: bool,
    pub compact: bool,
}

impl TextField {
    pub fn new(
        initial: &str,
        caption: impl Into<SharedString>,
        placeholder: impl Into<SharedString>,
        options: TextFieldOptions,
        palette: Palette,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Self {
        let TextFieldOptions { live, compact } = options;
        let focus_handle = cx.focus_handle();
        let focus_sub = cx.on_focus(&focus_handle, window, |this, _, cx| {
            this.reset_blink(cx);
        });
        let blur_sub = cx.on_blur(&focus_handle, window, |this, _, cx| {
            this.is_selecting = false;
            this.blink_task = None;
            this.cursor_visible = false;
            if !this.live && this.dirty && this.submit_on_blur {
                this.dirty = false;
                let value = this.content.clone();
                this.baseline.clone_from(&value);
                cx.emit(TextFieldEvent::Submit(value));
            } else if this.compact {
                cx.emit(TextFieldEvent::Cancel);
            }
            cx.notify();
        });
        let initial = sanitize_text(initial, MAX_LENGTH);
        let len = initial.len();
        Self {
            focus_handle,
            baseline: initial.clone(),
            content: initial,
            placeholder: placeholder.into(),
            caption: caption.into(),
            tooltip_text: None,
            palette,
            live,
            compact,
            submit_on_blur: true,
            selected_range: len..len,
            selection_reversed: false,
            marked_range: None,
            last_layout: None,
            last_bounds: None,
            scroll_offset: px(0.0),
            is_selecting: false,
            cursor_visible: true,
            dirty: false,
            undo_stack: Vec::new(),
            redo_stack: Vec::new(),
            blink_task: None,
            _focus_sub: focus_sub,
            _blur_sub: blur_sub,
        }
    }

    pub fn sync(
        &mut self,
        initial: &str,
        caption: impl Into<SharedString>,
        placeholder: impl Into<SharedString>,
        tooltip: Option<SharedString>,
        palette: Palette,
        window: &Window,
    ) {
        self.caption = caption.into();
        self.placeholder = placeholder.into();
        self.tooltip_text = tooltip;
        self.palette = palette;
        if !self.focus_handle.is_focused(window) && !self.dirty {
            let clean = sanitize_text(initial, MAX_LENGTH);
            if self.baseline != clean || self.content != clean {
                let len = clean.len();
                self.content = clean.clone();
                self.baseline = clean;
                self.selected_range = len..len;
                self.selection_reversed = false;
                self.marked_range = None;
                self.scroll_offset = px(0.0);
                self.undo_stack.clear();
                self.redo_stack.clear();
            }
        }
    }

    pub fn focus_and_select_all(
        &mut self,
        initial: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let clean = sanitize_text(initial, MAX_LENGTH);
        let len = clean.len();
        self.content = clean.clone();
        self.baseline = clean;
        self.selected_range = 0..len;
        self.selection_reversed = false;
        self.marked_range = None;
        self.scroll_offset = px(0.0);
        self.dirty = false;
        self.undo_stack.clear();
        self.redo_stack.clear();
        self.focus_handle.focus(window, cx);
        window.prevent_default();
        self.reset_blink(cx);
    }

    pub fn set_submit_on_blur(&mut self, value: bool) {
        self.submit_on_blur = value;
    }

    pub fn focus_only(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.focus_handle.focus(window, cx);
        self.reset_blink(cx);
    }

    pub fn is_dirty(&self) -> bool {
        self.dirty && self.content != self.baseline
    }

    pub fn submit_now(&mut self, cx: &mut Context<Self>) {
        self.dirty = false;
        self.baseline.clone_from(&self.content);
        cx.emit(TextFieldEvent::Submit(self.content.clone()));
        cx.notify();
    }

    fn reset_blink(&mut self, cx: &mut Context<Self>) {
        self.cursor_visible = true;
        self.blink_task = Some(cx.spawn(async move |this, cx| {
            loop {
                cx.background_executor().timer(BLINK_INTERVAL).await;
                let keep_running = this
                    .update(cx, |field, cx| {
                        field.cursor_visible = !field.cursor_visible;
                        cx.notify();
                    })
                    .is_ok();
                if !keep_running {
                    break;
                }
            }
        }));
        cx.notify();
    }

    fn push_undo(&mut self) {
        if self.undo_stack.len() >= MAX_HISTORY {
            self.undo_stack.remove(0);
        }
        self.undo_stack.push(Snapshot {
            content: self.content.clone(),
            selected: self.selected_range.clone(),
            reversed: self.selection_reversed,
        });
        self.redo_stack.clear();
    }

    fn undo(&mut self, window: &Window, cx: &mut Context<Self>) {
        if let Some(previous) = self.undo_stack.pop() {
            self.redo_stack.push(Snapshot {
                content: self.content.clone(),
                selected: self.selected_range.clone(),
                reversed: self.selection_reversed,
            });
            self.content = previous.content;
            self.selected_range = previous.selected;
            self.selection_reversed = previous.reversed;
            self.marked_range = None;
            self.dirty = self.content != self.baseline;
            self.notify_change(window, cx);
        }
    }

    fn redo(&mut self, window: &Window, cx: &mut Context<Self>) {
        if let Some(next) = self.redo_stack.pop() {
            self.undo_stack.push(Snapshot {
                content: self.content.clone(),
                selected: self.selected_range.clone(),
                reversed: self.selection_reversed,
            });
            self.content = next.content;
            self.selected_range = next.selected;
            self.selection_reversed = next.reversed;
            self.marked_range = None;
            self.dirty = self.content != self.baseline;
            self.notify_change(window, cx);
        }
    }

    fn notify_change(&mut self, window: &Window, cx: &mut Context<Self>) {
        window.notify_text_input_changed(&self.focus_handle);
        if self.live {
            cx.emit(TextFieldEvent::Change(self.content.clone()));
        }
        self.reset_blink(cx);
    }

    fn cursor_offset(&self) -> usize {
        if self.selection_reversed {
            self.selected_range.start
        } else {
            self.selected_range.end
        }
    }

    fn move_to(&mut self, offset: usize, window: &Window, cx: &mut Context<Self>) {
        let offset = clamp_boundary(&self.content, offset);
        self.selected_range = offset..offset;
        self.selection_reversed = false;
        window.notify_text_selection_changed(&self.focus_handle);
        self.reset_blink(cx);
    }

    fn select_to(&mut self, offset: usize, window: &Window, cx: &mut Context<Self>) {
        let offset = clamp_boundary(&self.content, offset);
        if self.selection_reversed {
            self.selected_range.start = offset;
        } else {
            self.selected_range.end = offset;
        }
        if self.selected_range.end < self.selected_range.start {
            self.selection_reversed = !self.selection_reversed;
            self.selected_range = self.selected_range.end..self.selected_range.start;
        }
        window.notify_text_selection_changed(&self.focus_handle);
        self.reset_blink(cx);
    }

    fn select_all(&mut self, window: &Window, cx: &mut Context<Self>) {
        self.selected_range = 0..self.content.len();
        self.selection_reversed = false;
        self.sync_primary(cx);
        window.notify_text_selection_changed(&self.focus_handle);
        self.reset_blink(cx);
    }

    fn sync_primary(&self, cx: &mut Context<Self>) {
        if !self.selected_range.is_empty() {
            cx.write_to_primary(ClipboardItem::new_string(
                self.content[self.selected_range.clone()].to_owned(),
            ));
        }
    }

    fn copy(&self, cx: &mut Context<Self>) {
        if !self.selected_range.is_empty() {
            cx.write_to_clipboard(ClipboardItem::new_string(
                self.content[self.selected_range.clone()].to_owned(),
            ));
        }
    }

    fn cut(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if !self.selected_range.is_empty() {
            self.copy(cx);
            self.replace_text_in_range(None, "", window, cx);
        }
    }

    fn paste(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(text) = cx.read_from_clipboard().and_then(|item| item.text()) {
            let cleaned = text.replace(['\r', '\n', '\t'], " ");
            self.replace_text_in_range(None, &cleaned, window, cx);
        }
    }

    fn index_for_mouse_position(&self, position: Point<Pixels>) -> usize {
        if self.content.is_empty() {
            return 0;
        }
        let (Some(bounds), Some(line)) = (self.last_bounds.as_ref(), self.last_layout.as_ref())
        else {
            return self.content.len();
        };
        let local_x = position.x - bounds.left() + self.scroll_offset;
        if local_x <= px(0.0) {
            return 0;
        }
        line.closest_index_for_x(local_x)
    }

    fn on_mouse_down(
        &mut self,
        event: &MouseDownEvent,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.focus_handle.focus(window, cx);
        let offset = self.index_for_mouse_position(event.position);
        if event.click_count >= 3 {
            self.is_selecting = false;
            self.select_all(window, cx);
        } else if event.click_count == 2 {
            self.is_selecting = false;
            let range = word_range_at(&self.content, offset);
            self.selected_range = range;
            self.selection_reversed = false;
            self.sync_primary(cx);
            window.notify_text_selection_changed(&self.focus_handle);
            self.reset_blink(cx);
        } else if event.modifiers.shift {
            self.is_selecting = true;
            self.select_to(offset, window, cx);
        } else {
            self.is_selecting = true;
            self.move_to(offset, window, cx);
        }
        window.prevent_default();
        cx.stop_propagation();
    }

    fn on_middle_mouse_down(
        &mut self,
        event: &MouseDownEvent,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.focus_handle.focus(window, cx);
        if self.selected_range.is_empty() {
            let offset = self.index_for_mouse_position(event.position);
            self.move_to(offset, window, cx);
        }
        if let Some(text) = cx.read_from_primary().and_then(|item| item.text()) {
            let cleaned = text.replace(['\r', '\n', '\t'], " ");
            self.replace_text_in_range(None, &cleaned, window, cx);
        }
        window.prevent_default();
        cx.stop_propagation();
    }

    fn on_mouse_move(
        &mut self,
        event: &MouseMoveEvent,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.is_selecting {
            let offset = self.index_for_mouse_position(event.position);
            self.select_to(offset, window, cx);
        }
    }

    fn on_mouse_up(&mut self, _: &MouseUpEvent, _: &mut Window, cx: &mut Context<Self>) {
        if self.is_selecting {
            self.is_selecting = false;
            self.sync_primary(cx);
        }
    }

    fn on_key_down(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let key = &event.keystroke;
        let ctrl = key.modifiers.control;
        let shift = key.modifiers.shift;
        let alt = key.modifiers.alt;
        let platform = key.modifiers.platform;

        match key.key.as_str() {
            "escape" => {
                if self.live {
                    if !self.content.is_empty() {
                        self.push_undo();
                        self.content.clear();
                        self.selected_range = 0..0;
                        self.selection_reversed = false;
                        self.scroll_offset = px(0.0);
                        self.notify_change(window, cx);
                        cx.stop_propagation();
                    }
                } else {
                    self.content.clone_from(&self.baseline);
                    let len = self.content.len();
                    self.selected_range = len..len;
                    self.selection_reversed = false;
                    self.marked_range = None;
                    self.dirty = false;
                    self.undo_stack.clear();
                    self.redo_stack.clear();
                    cx.emit(TextFieldEvent::Cancel);
                    cx.stop_propagation();
                    cx.notify();
                }
            }
            "enter" => {
                if !self.live {
                    self.submit_now(cx);
                }
                cx.stop_propagation();
            }
            "a" if ctrl && !alt && !platform => {
                self.select_all(window, cx);
                cx.stop_propagation();
            }
            "c" if ctrl && !alt && !platform => {
                self.copy(cx);
                cx.stop_propagation();
            }
            "copy" => {
                self.copy(cx);
                cx.stop_propagation();
            }
            "insert" if ctrl && !shift => {
                self.copy(cx);
                cx.stop_propagation();
            }
            "x" if ctrl && !alt && !platform => {
                self.cut(window, cx);
                cx.stop_propagation();
            }
            "cut" => {
                self.cut(window, cx);
                cx.stop_propagation();
            }
            "delete" if shift && !ctrl => {
                self.cut(window, cx);
                cx.stop_propagation();
            }
            "v" if ctrl && !alt && !platform => {
                self.paste(window, cx);
                cx.stop_propagation();
            }
            "paste" => {
                self.paste(window, cx);
                cx.stop_propagation();
            }
            "insert" if shift && !ctrl => {
                self.paste(window, cx);
                cx.stop_propagation();
            }
            "z" if ctrl && shift && !alt && !platform => {
                self.redo(window, cx);
                cx.stop_propagation();
            }
            "y" if ctrl && !alt && !platform => {
                self.redo(window, cx);
                cx.stop_propagation();
            }
            "z" if ctrl && !alt && !platform => {
                self.undo(window, cx);
                cx.stop_propagation();
            }
            "left" if !alt && !platform => {
                let target = if ctrl {
                    previous_word_boundary(&self.content, self.cursor_offset())
                } else if !shift && !self.selected_range.is_empty() {
                    self.selected_range.start
                } else {
                    previous_grapheme(&self.content, self.cursor_offset())
                };
                if shift {
                    self.select_to(target, window, cx);
                } else {
                    self.move_to(target, window, cx);
                }
                cx.stop_propagation();
            }
            "right" if !alt && !platform => {
                let target = if ctrl {
                    next_word_boundary(&self.content, self.cursor_offset())
                } else if !shift && !self.selected_range.is_empty() {
                    self.selected_range.end
                } else {
                    next_grapheme(&self.content, self.cursor_offset())
                };
                if shift {
                    self.select_to(target, window, cx);
                } else {
                    self.move_to(target, window, cx);
                }
                cx.stop_propagation();
            }
            "home" if !alt && !platform => {
                if shift {
                    self.select_to(0, window, cx);
                } else {
                    self.move_to(0, window, cx);
                }
                cx.stop_propagation();
            }
            "end" if !alt && !platform => {
                let end = self.content.len();
                if shift {
                    self.select_to(end, window, cx);
                } else {
                    self.move_to(end, window, cx);
                }
                cx.stop_propagation();
            }
            "backspace" if !alt && !platform => {
                if self.selected_range.is_empty() {
                    let prev = if ctrl {
                        previous_word_boundary(&self.content, self.cursor_offset())
                    } else {
                        previous_grapheme(&self.content, self.cursor_offset())
                    };
                    if prev < self.cursor_offset() {
                        self.select_to(prev, window, cx);
                        self.replace_text_in_range(None, "", window, cx);
                    }
                } else {
                    self.replace_text_in_range(None, "", window, cx);
                }
                cx.stop_propagation();
            }
            "delete" if !alt && !platform => {
                if self.selected_range.is_empty() {
                    let next = if ctrl {
                        next_word_boundary(&self.content, self.cursor_offset())
                    } else {
                        next_grapheme(&self.content, self.cursor_offset())
                    };
                    if next > self.cursor_offset() {
                        self.select_to(next, window, cx);
                        self.replace_text_in_range(None, "", window, cx);
                    }
                } else {
                    self.replace_text_in_range(None, "", window, cx);
                }
                cx.stop_propagation();
            }
            // Allow Tab / Shift+Tab and Ctrl+Q to propagate to Settings.
            "tab" => {}
            "q" if ctrl => {}
            _ if ctrl || alt || platform => {}
            // Printable characters flow cleanly to WaylandWindow -> EntityInputHandler::replace_text_in_range.
            _ => {}
        }
    }

    fn offset_from_utf16(&self, offset: usize) -> usize {
        offset_from_utf16(&self.content, offset)
    }

    fn offset_to_utf16(&self, offset: usize) -> usize {
        offset_to_utf16(&self.content, offset)
    }

    fn range_to_utf16(&self, range: &Range<usize>) -> Range<usize> {
        self.offset_to_utf16(range.start)..self.offset_to_utf16(range.end)
    }

    fn range_from_utf16(&self, range_utf16: &Range<usize>) -> Range<usize> {
        self.offset_from_utf16(range_utf16.start)..self.offset_from_utf16(range_utf16.end)
    }
}

impl EntityInputHandler for TextField {
    fn text_for_range(
        &mut self,
        range_utf16: Range<usize>,
        actual_range: &mut Option<Range<usize>>,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<String> {
        let range = self.range_from_utf16(&range_utf16);
        actual_range.replace(self.range_to_utf16(&range));
        Some(self.content[range].to_owned())
    }

    fn selected_text_range(
        &mut self,
        _: bool,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<UTF16Selection> {
        Some(UTF16Selection {
            range: self.range_to_utf16(&self.selected_range),
            reversed: self.selection_reversed,
        })
    }

    fn set_selected_text_range(
        &mut self,
        range_utf16: Range<usize>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.selected_range = self.range_from_utf16(&range_utf16);
        self.selection_reversed = false;
        window.notify_text_selection_changed(&self.focus_handle);
        self.reset_blink(cx);
    }

    fn text_length_utf16(&mut self, _: &mut Window, _: &mut Context<Self>) -> Option<usize> {
        Some(self.content.encode_utf16().count())
    }

    fn marked_text_range(&self, _: &mut Window, _: &mut Context<Self>) -> Option<Range<usize>> {
        self.marked_range
            .as_ref()
            .map(|range| self.range_to_utf16(range))
    }

    fn unmark_text(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.marked_range = None;
        window.notify_text_input_changed(&self.focus_handle);
        cx.notify();
    }

    fn replace_text_in_range(
        &mut self,
        range_utf16: Option<Range<usize>>,
        new_text: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let range = range_utf16
            .as_ref()
            .map(|r| self.range_from_utf16(r))
            .or_else(|| self.marked_range.clone())
            .unwrap_or_else(|| self.selected_range.clone());
        let remaining = MAX_LENGTH.saturating_sub(
            self.content.chars().count() - self.content[range.clone()].chars().count(),
        );
        let addition = sanitize_text(new_text, remaining);
        if range.is_empty() && addition.is_empty() {
            return;
        }
        self.push_undo();
        self.content.replace_range(range.clone(), &addition);
        let cursor = range.start + addition.len();
        self.selected_range = cursor..cursor;
        self.selection_reversed = false;
        self.marked_range = None;
        self.dirty = self.content != self.baseline;
        self.notify_change(window, cx);
    }

    fn replace_and_mark_text_in_range(
        &mut self,
        range_utf16: Option<Range<usize>>,
        new_text: &str,
        new_selected_range_utf16: Option<Range<usize>>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let range = range_utf16
            .as_ref()
            .map(|r| self.range_from_utf16(r))
            .or_else(|| self.marked_range.clone())
            .unwrap_or_else(|| self.selected_range.clone());
        let remaining = MAX_LENGTH.saturating_sub(
            self.content.chars().count() - self.content[range.clone()].chars().count(),
        );
        let addition = sanitize_text(new_text, remaining);
        self.content.replace_range(range.clone(), &addition);
        if !addition.is_empty() {
            self.marked_range = Some(range.start..range.start + addition.len());
        } else {
            self.marked_range = None;
        }
        let insertion_start_utf16 = self.offset_to_utf16(range.start);
        let inserted_length_utf16 = addition.encode_utf16().count();
        self.selected_range = new_selected_range_utf16
            .map(|selected| {
                self.range_from_utf16(
                    &(insertion_start_utf16 + selected.start.min(inserted_length_utf16)
                        ..insertion_start_utf16 + selected.end.min(inserted_length_utf16)),
                )
            })
            .unwrap_or_else(|| range.start + addition.len()..range.start + addition.len());
        self.selection_reversed = false;
        self.dirty = self.content != self.baseline;
        self.notify_change(window, cx);
    }

    fn bounds_for_range(
        &mut self,
        range_utf16: Range<usize>,
        bounds: Bounds<Pixels>,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<Bounds<Pixels>> {
        let last_layout = self.last_layout.as_ref()?;
        if last_layout.text.as_ref() != self.content.as_str() {
            return None;
        }
        let range = self.range_from_utf16(&range_utf16);
        Some(Bounds::from_corners(
            point(
                bounds.left() + last_layout.x_for_index(range.start) - self.scroll_offset,
                bounds.top(),
            ),
            point(
                bounds.left() + last_layout.x_for_index(range.end) - self.scroll_offset,
                bounds.bottom(),
            ),
        ))
    }

    fn selection_bounds_for_range(
        &mut self,
        range_utf16: Range<usize>,
        bounds: Bounds<Pixels>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Vec<Bounds<Pixels>> {
        self.bounds_for_range(range_utf16, bounds, window, cx)
            .into_iter()
            .collect()
    }

    fn character_index_for_point(
        &mut self,
        position: Point<Pixels>,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<usize> {
        let last_bounds = self.last_bounds?;
        let last_layout = self.last_layout.as_ref()?;
        if last_layout.text.as_ref() != self.content.as_str() {
            return None;
        }
        let local_x = (position.x - last_bounds.left() + self.scroll_offset).max(px(0.0));
        let utf8_index = last_layout.closest_index_for_x(local_x);
        Some(self.offset_to_utf16(utf8_index))
    }
}

struct TextElement {
    input: Entity<TextField>,
}

struct PrepaintState {
    line: Option<ShapedLine>,
    cursor: Option<PaintQuad>,
    selection: Option<PaintQuad>,
    scroll_offset: Pixels,
}

impl Element for TextElement {
    type RequestLayoutState = ();
    type PrepaintState = PrepaintState;

    fn id(&self) -> Option<ElementId> {
        None
    }

    fn source_location(&self) -> Option<&'static core::panic::Location<'static>> {
        None
    }

    fn request_layout(
        &mut self,
        _: Option<&GlobalElementId>,
        _: Option<&gpui::InspectorElementId>,
        window: &mut Window,
        cx: &mut App,
    ) -> (LayoutId, Self::RequestLayoutState) {
        let mut style = Style::default();
        style.size.width = relative(1.0).into();
        style.size.height = window.line_height().into();
        (window.request_layout(style, [], cx), ())
    }

    fn prepaint(
        &mut self,
        _: Option<&GlobalElementId>,
        _: Option<&gpui::InspectorElementId>,
        bounds: Bounds<Pixels>,
        _: &mut Self::RequestLayoutState,
        window: &mut Window,
        cx: &mut App,
    ) -> Self::PrepaintState {
        let input = self.input.read(cx);
        let p = input.palette;
        let is_empty = input.content.is_empty();
        let selected_range = input.selected_range.clone();
        let cursor = input.cursor_offset();
        let focused = input.focus_handle.is_focused(window);
        let cursor_visible = input.cursor_visible;
        let style = window.text_style();
        let font_size = style.font_size.to_pixels(window.rem_size());

        let (display_text, text_color) = if is_empty {
            (input.placeholder.clone(), p.quiet)
        } else {
            (SharedString::from(input.content.clone()), p.text)
        };

        let run = TextRun {
            len: display_text.len(),
            font: style.font(),
            color: text_color.into(),
            background_color: None,
            underline: None,
            strikethrough: None,
        };
        let runs = if !is_empty && let Some(marked_range) = input.marked_range.as_ref() {
            vec![
                TextRun {
                    len: marked_range.start,
                    ..run.clone()
                },
                TextRun {
                    len: marked_range.end - marked_range.start,
                    underline: Some(UnderlineStyle {
                        color: Some(run.color),
                        thickness: px(1.0),
                        wavy: false,
                    }),
                    ..run.clone()
                },
                TextRun {
                    len: display_text.len().saturating_sub(marked_range.end),
                    ..run
                },
            ]
            .into_iter()
            .filter(|run| run.len > 0)
            .collect()
        } else {
            vec![run]
        };

        let line = window
            .text_system()
            .shape_line(display_text, font_size, &runs, None);

        let mut scroll_offset = input.scroll_offset;
        let visible_width = bounds.size.width.max(px(1.0));
        if is_empty {
            scroll_offset = px(0.0);
        } else {
            let cursor_x = line.x_for_index(cursor);
            let caret_pad = px(2.0);
            if cursor_x < scroll_offset {
                scroll_offset = cursor_x;
            } else if cursor_x + caret_pad > scroll_offset + visible_width {
                scroll_offset = cursor_x + caret_pad - visible_width;
            }
            let max_scroll = (line.width + caret_pad - visible_width).max(px(0.0));
            scroll_offset = scroll_offset.clamp(px(0.0), max_scroll);
        }

        let cursor_x = if is_empty {
            px(0.0)
        } else {
            line.x_for_index(cursor) - scroll_offset
        };
        let (selection, cursor_quad) = if !focused {
            (None, None)
        } else if selected_range.is_empty() {
            let caret = cursor_visible.then(|| {
                fill(
                    Bounds::new(
                        point(bounds.left() + cursor_x, bounds.top() + px(1.0)),
                        size(px(1.5), (bounds.size.height - px(2.0)).max(px(10.0))),
                    ),
                    p.blue,
                )
            });
            (None, caret)
        } else {
            let start_x = line.x_for_index(selected_range.start) - scroll_offset;
            let end_x = line.x_for_index(selected_range.end) - scroll_offset;
            (
                Some(fill(
                    Bounds::from_corners(
                        point(bounds.left() + start_x, bounds.top()),
                        point(bounds.left() + end_x, bounds.bottom()),
                    ),
                    p.select,
                )),
                None,
            )
        };

        PrepaintState {
            line: Some(line),
            cursor: cursor_quad,
            selection,
            scroll_offset,
        }
    }

    fn paint(
        &mut self,
        _: Option<&GlobalElementId>,
        _: Option<&gpui::InspectorElementId>,
        bounds: Bounds<Pixels>,
        _: &mut Self::RequestLayoutState,
        prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        let (focus_handle, is_selecting) = {
            let input = self.input.read(cx);
            (input.focus_handle.clone(), input.is_selecting)
        };
        window.handle_input(
            &focus_handle,
            ElementInputHandler::new(bounds, self.input.clone()),
            cx,
        );

        let scroll_offset = prepaint.scroll_offset;
        let line = prepaint.line.take().expect("shaped line");
        window.with_content_mask(Some(ContentMask { bounds }), |window| {
            if let Some(selection) = prepaint.selection.take() {
                window.paint_quad(selection);
            }
            let _ = line.paint(
                point(bounds.origin.x - scroll_offset, bounds.origin.y),
                window.line_height(),
                TextAlign::Left,
                None,
                window,
                cx,
            );
            if focus_handle.is_focused(window)
                && let Some(cursor) = prepaint.cursor.take()
            {
                window.paint_quad(cursor);
            }
        });

        self.input.update(cx, |input, _| {
            input.last_layout = Some(line);
            input.last_bounds = Some(bounds);
            input.scroll_offset = scroll_offset;
        });

        if is_selecting {
            let entity = self.input.clone();
            window.on_mouse_event(move |event: &MouseMoveEvent, phase, window, cx| {
                if phase == DispatchPhase::Bubble {
                    entity.update(cx, |input, cx| input.on_mouse_move(event, window, cx));
                }
            });
            let entity_up = self.input.clone();
            window.on_mouse_event(move |event: &MouseUpEvent, phase, window, cx| {
                if phase == DispatchPhase::Bubble && event.button == MouseButton::Left {
                    entity_up.update(cx, |input, cx| input.on_mouse_up(event, window, cx));
                }
            });
        }
    }
}

impl Render for TextField {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let focused = self.focus_handle.is_focused(window);
        let tooltip = self.tooltip_text.clone();
        div()
            .id(("text-field", cx.entity_id().as_u64()))
            .role(Role::TextInput)
            .aria_label(self.caption.clone())
            .aria_value(self.content.clone())
            .aria_placeholder(self.placeholder.clone())
            .key_context("TextField")
            .track_focus(&self.focus_handle)
            .tab_index(0)
            .cursor(CursorStyle::IBeam)
            .w_full()
            .h(px(if self.compact { 23.0 } else { 26.0 }))
            .rounded(px(5.0))
            .bg(p.well)
            .border_1()
            .border_color(if focused { p.blue } else { p.line })
            .when(!focused, move |el| {
                el.hover(move |style| style.border_color(p.quiet))
            })
            .px(px(7.0))
            .flex()
            .items_center()
            .min_w_0()
            .overflow_hidden()
            .on_key_down(cx.listener(Self::on_key_down))
            .on_mouse_down(MouseButton::Left, cx.listener(Self::on_mouse_down))
            .on_mouse_down(MouseButton::Middle, cx.listener(Self::on_middle_mouse_down))
            .on_mouse_up(MouseButton::Left, cx.listener(Self::on_mouse_up))
            .on_mouse_up_out(MouseButton::Left, cx.listener(Self::on_mouse_up))
            .when_some(tooltip, move |el, tip| {
                el.tooltip(crate::style::tooltip_view(tip, p))
            })
            .child(TextElement { input: cx.entity() })
    }
}

pub fn sanitize_text(text: &str, max_chars: usize) -> String {
    text.chars()
        .filter(|ch| !ch.is_control())
        .take(max_chars)
        .collect()
}

pub fn clamp_boundary(text: &str, offset: usize) -> usize {
    let mut offset = offset.min(text.len());
    while offset > 0 && !text.is_char_boundary(offset) {
        offset -= 1;
    }
    offset
}

pub fn previous_grapheme(text: &str, offset: usize) -> usize {
    let offset = clamp_boundary(text, offset);
    text[..offset]
        .grapheme_indices(true)
        .next_back()
        .map_or(0, |(idx, _)| idx)
}

pub fn next_grapheme(text: &str, offset: usize) -> usize {
    let offset = clamp_boundary(text, offset);
    text[offset..]
        .grapheme_indices(true)
        .nth(1)
        .map_or(text.len(), |(idx, _)| offset + idx)
}

fn is_word_char(ch: char) -> bool {
    ch.is_alphanumeric() || ch == '_'
}

pub fn previous_word_boundary(text: &str, offset: usize) -> usize {
    let offset = clamp_boundary(text, offset);
    let mut iter = text[..offset].char_indices().rev().peekable();
    while let Some(&(_, ch)) = iter.peek() {
        if !is_word_char(ch) {
            iter.next();
        } else {
            break;
        }
    }
    let mut boundary = 0;
    for (idx, ch) in iter {
        if is_word_char(ch) {
            boundary = idx;
        } else {
            break;
        }
    }
    boundary
}

pub fn next_word_boundary(text: &str, offset: usize) -> usize {
    let offset = clamp_boundary(text, offset);
    let mut iter = text[offset..].char_indices().peekable();
    while let Some(&(_, ch)) = iter.peek() {
        if !is_word_char(ch) {
            iter.next();
        } else {
            break;
        }
    }
    while let Some(&(rel, ch)) = iter.peek() {
        if is_word_char(ch) {
            iter.next();
        } else {
            return offset + rel;
        }
    }
    text.len()
}

pub fn word_range_at(text: &str, offset: usize) -> Range<usize> {
    if text.is_empty() {
        return 0..0;
    }
    let mut offset = clamp_boundary(text, offset);
    if offset == text.len() {
        offset = previous_grapheme(text, offset);
    }
    let target_word = text[offset..].chars().next().is_some_and(is_word_char);
    let mut start = offset;
    for (idx, ch) in text[..offset].char_indices().rev() {
        if is_word_char(ch) == target_word {
            start = idx;
        } else {
            break;
        }
    }
    let mut end = offset;
    for (rel, ch) in text[offset..].char_indices() {
        if is_word_char(ch) == target_word {
            end = offset + rel + ch.len_utf8();
        } else {
            break;
        }
    }
    start..end
}

fn offset_from_utf16(text: &str, offset: usize) -> usize {
    let mut utf8_offset = 0;
    let mut utf16_count = 0;
    for ch in text.chars() {
        if utf16_count >= offset {
            break;
        }
        utf16_count += ch.len_utf16();
        utf8_offset += ch.len_utf8();
    }
    utf8_offset
}

fn offset_to_utf16(text: &str, offset: usize) -> usize {
    let offset = clamp_boundary(text, offset);
    text[..offset].encode_utf16().count()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn grapheme_and_word_navigation_handles_unicode() {
        let text = "Café  editor_2! test";
        assert_eq!(next_grapheme(text, 0), 1);
        let cafe_end = "Café".len();
        assert_eq!(previous_grapheme(text, cafe_end), 3);
        assert_eq!(next_word_boundary(text, 0), cafe_end);
        assert_eq!(
            next_word_boundary(text, cafe_end),
            cafe_end + 2 + "editor_2".len()
        );
        assert_eq!(
            previous_word_boundary(text, text.len()),
            text.len() - "test".len()
        );
        assert_eq!(word_range_at(text, 2), 0..cafe_end);
        assert_eq!(
            word_range_at(text, cafe_end + 4),
            (cafe_end + 2)..(cafe_end + 2 + "editor_2".len())
        );
    }

    #[test]
    fn utf16_conversion_handles_multibyte_chars() {
        let text = "a😀é";
        assert_eq!(offset_to_utf16(text, 1), 1);
        assert_eq!(offset_to_utf16(text, 5), 3);
        assert_eq!(offset_from_utf16(text, 3), 5);
        assert_eq!(offset_from_utf16(text, 4), text.len());
    }

    #[test]
    fn sanitize_strips_control_chars_and_bounds_length() {
        assert_eq!(sanitize_text("ab\ncd\x07ef", 5), "abcde");
    }
}
