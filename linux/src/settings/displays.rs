//! The displays as they stand on the desk, and the desktop that a collection shows on each.
use super::dialog::Answer;
use super::icons::problem;
use super::menu::MenuItem;
use super::text_field::TextFieldOptions;
use super::widgets::{
    Help, Kind, button, chip, choice, chooser, column, control, flow, more_button, note, row,
    section_with, title,
};
use super::{FieldTarget, Open, Settings};
use crate::overlay::text_width;
use crate::platform::{Collection, Output, UiCommand};
use crate::style::MEDIUM;
use gpui::{AnyElement, Context, Div, FontWeight, SharedString, Window, div, prelude::*, px};

/// The space for the drawing of all displays.
const SPACE: (f32, f32) = (580.0, 210.0);
/// Below each screen are its foot and its name.
const FOOT: f32 = 34.0;
/// Displays touch each other in KDE, drawn ones need some space.
const GAP: f32 = 12.0;
const LARGEST: f32 = 176.0;
/// Room around a drawn display for the ring of the keyboard focus.
const RING: f32 = 4.0;

#[derive(Clone, Copy, Debug, PartialEq)]
struct Rect {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
}

impl Rect {
    fn right(self) -> f32 {
        self.x + self.width
    }

    fn bottom(self) -> f32 {
        self.y + self.height
    }

    fn overlaps(self, other: Self) -> bool {
        self.x + 1.0 < other.right()
            && other.x + 1.0 < self.right()
            && self.y + 1.0 < other.bottom()
            && other.y + 1.0 < self.bottom()
    }
}

fn largest(values: impl Iterator<Item = f32>) -> f32 {
    values.fold(0.0, f32::max)
}

/// The places of the displays in KDE. If two show the same, all of them stand in one row.
fn frames(outputs: &[Output]) -> Vec<Rect> {
    let frames: Vec<Rect> = outputs
        .iter()
        .map(|output| Rect {
            x: output.x as f32,
            y: output.y as f32,
            width: output.width.max(1) as f32,
            height: output.height.max(1) as f32,
        })
        .collect();
    let is_mirror =
        |(index, frame): (usize, &Rect)| frames[..index].iter().any(|other| frame.overlaps(*other));
    if !frames.iter().enumerate().any(is_mirror) {
        return frames;
    }
    let tallest = largest(frames.iter().map(|frame| frame.height));
    let mut x = 0.0;
    let in_a_row = |frame: Rect| {
        let y = tallest - frame.height;
        let placed = Rect { x, y, ..frame };
        x += frame.width;
        placed
    };
    frames.into_iter().map(in_a_row).collect()
}

/// How many rows of displays are above this one.
fn level(frame: Rect, frames: &[Rect]) -> usize {
    let above = |other: &&Rect| other.bottom() <= frame.y + 1.0 && other.y < frame.y;
    let above = frames.iter().filter(above);
    let levels = above.map(|other| level(*other, frames) + 1);
    levels.max().unwrap_or(0)
}

/// Places drawn screens like the real ones on the desk.
fn arrange(outputs: &[Output]) -> Vec<Rect> {
    let frames = frames(outputs);
    let left = frames.iter().map(|frame| frame.x).reduce(f32::min);
    let top = frames.iter().map(|frame| frame.y).reduce(f32::min);
    let (Some(left), Some(top)) = (left, top) else {
        return Vec::new();
    };
    let width = largest(frames.iter().map(|frame| frame.right() - left));
    let height = largest(frames.iter().map(|frame| frame.bottom() - top));
    let widest = largest(frames.iter().map(|frame| frame.width));
    let levels: Vec<f32> = frames
        .iter()
        .map(|frame| level(*frame, &frames) as f32)
        .collect();
    let feet = FOOT * (largest(levels.iter().copied()) + 1.0);
    let scale = (SPACE.0 / width)
        .min((SPACE.1 - feet).max(1.0) / height)
        .min(LARGEST / widest);
    frames
        .iter()
        .zip(levels)
        .map(|(frame, level)| Rect {
            x: (frame.x - left) * scale + GAP / 2.0,
            y: (frame.y - top) * scale + FOOT * level,
            width: (frame.width * scale - GAP).max(GAP),
            height: frame.height * scale,
        })
        .collect()
}

/// Some names as part of a sentence.
fn list(names: &[&str]) -> String {
    match names {
        [] => String::new(),
        [name] => (*name).to_owned(),
        [names @ .., last] => format!("{} and {last}", names.join(", ")),
    }
}

impl Settings {
    pub fn desktops(
        &mut self,
        collection: &Collection,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Option<Div> {
        let p = self.palette;
        if self.data.outputs.is_empty() {
            return None;
        }
        let outputs = self.data.outputs.clone();
        let screens = arrange(&outputs);
        let width = largest(screens.iter().map(|screen| screen.right())) + GAP / 2.0;
        let height = largest(screens.iter().map(|screen| screen.bottom())) + FOOT;
        let open = outputs
            .iter()
            .find(|output| self.open == Open::Display(output.id.clone()));
        let options = open.map(|output| self.display_options(collection, output, window, cx));
        let places = outputs.iter().zip(screens);
        let desk =
            div().relative().w(px(width)).h(px(height)).children(
                places.map(|(output, screen)| self.display(collection, output, screen, cx)),
            );
        let id = collection.id.clone();
        let buttons = row()
            .gap(px(6.0))
            .child(button(
                "collection-apply",
                format!("Switch to {}", collection.name),
                Kind::Usual,
                self.data.ready,
                format!(
                    "Shows the {} of {} on all displays.",
                    if self.data.independent {
                        "desktops"
                    } else {
                        "desktop"
                    },
                    collection.name
                ),
                self,
                cx,
                move |me, _, _| me.send(UiCommand::CollectionApply { id: id.clone() }),
            ))
            .child(more_button(
                "desktops-menu",
                "More for the desktops",
                p,
                cx,
                |me, place, window, cx| {
                    let ready = me.data.ready;
                    let action = |name: &'static str, command: UiCommand| {
                        MenuItem::new(name, move |me, _, _| me.send(command.clone())).enabled(ready)
                    };
                    let items = vec![
                        action("Refresh Displays", UiCommand::CollectionRefreshDisplays),
                        action(
                            "Reset Desktop Numbers",
                            UiCommand::CollectionResetAssignments,
                        ),
                        MenuItem::new("Match Desktops to Collections", |me, window, cx| {
                            me.match_desktops(window, cx);
                        })
                        .enabled(ready),
                        action(
                            "Open KDE Virtual Desktops",
                            UiCommand::OpenKcm {
                                panel: "kcm_kwin_virtualdesktops".to_string(),
                            },
                        )
                        .enabled(true)
                        .separated(),
                    ];
                    let name = "More for the desktops";
                    me.open_menu("desktops-menu", name, place, items, window, cx);
                },
            ));
        Some(
            section_with("Desktops", "", buttons, p)
                .child(desk)
                .children(options),
        )
    }

    /// Makes as many desktops as there are collections. Asks before any go.
    fn match_desktops(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let (count, them, remove) = match self.data.extra_desktops {
            0 => return self.send(UiCommand::CollectionEqualize),
            1 => ("one desktop".to_owned(), "it", "Remove Desktop"),
            count => (format!("{count} desktops"), "them", "Remove Desktops"),
        };
        self.ask(
            format!("Remove {count}?"),
            format!("No collection uses {them}. The windows on {them} move to other desktops."),
            vec![
                Answer::new(remove, |me, _, _| me.send(UiCommand::CollectionEqualize)),
                Answer::cancel(),
            ],
            window,
            cx,
        );
    }

    /// Which of the desktops a collection shows on a display. Nothing if it does not exist anymore.
    fn desktop_on(&self, collection: &Collection, output: &Output) -> Option<usize> {
        let own = collection
            .assignments
            .get(&output.id)
            .filter(|_| self.data.independent);
        let id = own.unwrap_or(&collection.desktop);
        let mut desktops = self.data.desktops.iter();
        desktops.position(|desktop| desktop.id == *id)
    }

    /// A laptop for the built-in display, a monitor on a foot for the others.
    fn display(
        &self,
        collection: &Collection,
        output: &Output,
        place: Rect,
        cx: &Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let open = Open::Display(output.id.clone());
        let selected = self.open == open;
        let desktop = self.desktop_on(collection, output);
        let number = desktop.map(|index| (index + 1).to_string());
        let name = desktop.map(|index| self.data.desktops[index].name.clone());
        // KDE names desktops like "Desktop 3", which the number says already.
        let own_name = name.clone().filter(|name| {
            let is_usual = |number: &String| name.ends_with(number.as_str());
            !name.is_empty() && !number.as_ref().is_some_and(is_usual)
        });
        let screen = column()
            .w(px(place.width))
            .h(px(place.height))
            .items_center()
            .justify_center()
            .gap(px(1.0))
            .rounded(px(6.0))
            .border(px(if selected { 2.0 } else { 1.0 }))
            .border_color(if selected {
                p.accent
            } else {
                p.secondary.opacity(0.6)
            })
            .bg(p.accent.alpha(if selected { 0.22 } else { 0.1 }))
            .child(match &number {
                Some(number) => div()
                    .text_size(px(26.0))
                    .line_height(px(31.0))
                    .font_weight(MEDIUM)
                    .child(number.clone()),
                None => div().child(problem(p.orange, 24.0)),
            })
            .children(own_name.map(|name| {
                div()
                    .max_w_full()
                    .px(px(6.0))
                    .truncate()
                    .text_size(px(10.0))
                    .line_height(px(13.0))
                    .text_color(p.secondary)
                    .child(name)
            }));
        let stand = |width: f32, height: f32| {
            div()
                .w(px(width))
                .h(px(height))
                .rounded(px(height / 2.0))
                .bg(p.tertiary)
        };
        let foot = if output.built_in {
            column().pt(px(2.0)).child(stand(place.width + 10.0, 5.0))
        } else {
            column()
                .items_center()
                .child(stand(10.0, 5.0).rounded(px(0.0)))
                .child(stand((place.width / 2.0).min(44.0), 3.0))
        };
        let caption = note(output.name.clone(), p)
            .pt(px(5.0))
            .flex_shrink_0()
            .w(px(place.width.max(90.0)))
            .truncate()
            .text_center();
        control(
            SharedString::from(format!("display-{}", output.id)),
            format!(
                "{}, {}",
                output.name,
                name.unwrap_or_else(|| "no desktop".to_owned())
            ),
            true,
            "Choose the desktop of this display",
            p,
            cx,
            move |me, _, window, cx| me.toggle_open(open.clone(), window, cx),
        )
        .aria_expanded(selected)
        .absolute()
        .left(px(place.x - RING))
        .top(px(place.y - RING))
        .w(px(place.width + 2.0 * RING))
        .h(px(place.height + FOOT + RING))
        .p(px(RING))
        .flex_col()
        .rounded(px(6.0 + RING))
        .child(screen)
        .child(foot.flex_shrink_0())
        .child(caption)
        .into_any_element()
    }

    fn display_options(
        &mut self,
        collection: &Collection,
        output: &Output,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let independent = self.data.independent;
        let several = self.data.outputs.len() > 1;
        let heading = if several && !independent {
            format!("Desktop of {}", collection.name)
        } else {
            format!("Desktop of {} on {}", collection.name, output.name)
        };
        let current = self.desktop_on(collection, output);
        let desktops = self.data.desktops.iter().enumerate();
        let chips = desktops.map(|(index, desktop)| {
            let others = self.data.collections.iter();
            let users: Vec<&str> = others
                .filter(|other| {
                    other.id != collection.id && self.desktop_on(other, output) == Some(index)
                })
                .map(|other| other.name.as_str())
                .collect();
            let help = match users.len() {
                0 => desktop.name.clone(),
                1 => format!("{} uses this desktop too", users[0]),
                _ => format!("{} use this desktop too", list(&users)),
            };
            let choose = if independent {
                UiCommand::CollectionOutput {
                    id: collection.id.clone(),
                    output: output.id.clone(),
                    desktop: desktop.id.clone(),
                }
            } else {
                UiCommand::CollectionEdit {
                    id: collection.id.clone(),
                    field: "desktop".to_string(),
                    value: desktop.id.clone(),
                }
            };
            chip(
                SharedString::from(format!("desktop-{}", desktop.id)),
                (index + 1).to_string(),
                current == Some(index),
                help,
                choose,
                self,
                cx,
            )
        });
        let chips = flow(6.0).children(chips);
        let edit = |field: &'static str| {
            let id = collection.id.clone();
            move |me: &mut Self, value: &str| {
                me.send(UiCommand::CollectionEdit {
                    id: id.clone(),
                    field: field.to_string(),
                    value: value.to_string(),
                });
            }
        };
        let mut rows: Vec<(String, AnyElement)> = Vec::new();
        if several && independent {
            let default = chooser(
                format!("base-desktop-{}", collection.id),
                "Default desktop",
                &collection.desktop,
                self.data.desktops.clone(),
                false,
                "For displays without a choice of their own, for example new ones.",
                self,
                cx,
                edit("desktop"),
            );
            rows.push(("Default desktop".to_owned(), default.into_any_element()));
        }
        if several {
            let outputs = self.data.outputs.iter();
            let screens = std::iter::once(choice("", "Display of the Active Window"))
                .chain(outputs.map(|output| choice(output.id.clone(), output.name.clone())))
                .collect();
            let place = chooser(
                format!("collection-display-{}", collection.id),
                "The switcher appears on",
                &collection.output,
                screens,
                true,
                Help::None,
                self,
                cx,
                edit("output"),
            );
            let name = format!("In {}, the switcher appears on", collection.name);
            rows.push((name, place.into_any_element()));
        }
        if let Some(index) = current {
            let desktop = self.data.desktops[index].clone();
            let name = format!("Name of desktop {}", index + 1);
            let field = self.field(
                format!("desktop-name-{}", desktop.id),
                FieldTarget::DesktopName(desktop.id),
                &desktop.name,
                name.clone(),
                name.clone(),
                TextFieldOptions {
                    compact: true,
                    ..TextFieldOptions::default()
                },
                window,
                cx,
            );
            rows.insert(
                0,
                (name, div().w(px(240.0)).child(field).into_any_element()),
            );
        }
        let names = rows.iter();
        let widths = names.map(|(name, _)| text_width(window, name, 13.0, FontWeight::NORMAL));
        let width = largest(widths).ceil() + 10.0;
        let rows = rows.into_iter().map(|(name, control)| {
            row()
                .child(div().w(px(width)).flex_shrink_0().child(name))
                .child(control)
        });
        let options = column()
            .gap(px(12.0))
            .child(title(heading.clone()))
            .child(chips)
            .child(column().gap(px(8.0)).children(rows))
            .when(several && !independent, |options| {
                options.child(note(
                    "KDE switches all displays together. Its settings can change that.",
                    p,
                ))
            });
        self.open_box(heading, options, None, cx)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn output(x: i32, y: i32, width: u32, height: u32) -> Output {
        Output {
            x,
            y,
            width,
            height,
            ..Output::default()
        }
    }

    #[test]
    fn displays_stand_where_they_really_are() {
        // A laptop at the lower left of a large monitor.
        let drawn = arrange(&[output(0, 360, 1440, 900), output(1440, 0, 2560, 1440)]);
        assert!(drawn[0].width < drawn[1].width);
        assert!((drawn[0].right() + GAP - drawn[1].x).abs() < 0.01);
        assert!(drawn[0].y > drawn[1].y);
        // One display above the other needs space for its foot and name.
        let drawn = arrange(&[output(0, 1080, 1920, 1080), output(0, 0, 1920, 1080)]);
        assert_eq!(drawn[0].x, drawn[1].x);
        assert!((drawn[1].bottom() + FOOT - drawn[0].y).abs() < 0.01);
    }

    #[test]
    fn the_drawing_of_many_displays_fits() {
        let many: Vec<_> = (0..7)
            .map(|index| output(index * 2560, 0, 2560, 1440))
            .collect();
        let drawn = arrange(&many);
        assert!(drawn[6].right() + GAP / 2.0 <= SPACE.0 + 0.01);
        // One display alone does not get huge.
        let drawn = arrange(&many[..1]);
        assert!((drawn[0].width + GAP - LARGEST).abs() < 0.01);
        assert!(drawn[0].bottom() + FOOT <= SPACE.1);
        // Displays that show the same stand next to each other.
        let same = arrange(&[output(0, 0, 1920, 1080), output(0, 0, 1280, 800)]);
        assert!(same[0].right() < same[1].x);
        assert!((same[0].bottom() - same[1].bottom()).abs() < 0.01);
        assert!(arrange(&[]).is_empty());
    }

    #[test]
    fn names_form_a_sentence() {
        assert_eq!(list(&["Work"]), "Work");
        assert_eq!(list(&["Work", "Study"]), "Work and Study");
        assert_eq!(
            list(&["Work", "Study", "Personal"]),
            "Work, Study and Personal"
        );
    }
}
