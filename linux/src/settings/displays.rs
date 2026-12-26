//! The displays as they stand on the desk, and the desktop that a collection shows on each.
use super::icons::Symbol;
use super::menu::MenuItem;
use super::widgets::{
    Help, SEMIBOLD, choice, chooser, column, control, icon_button, label, row, secondary, setting,
};
use super::{Open, Settings};
use crate::platform::{Collection, Output, UiCommand};
use gpui::{
    AnyElement, Context, Div, PathBuilder, SharedString, canvas, div, point, prelude::*, px,
};

/// The space for a drawn screen.
const SCREEN: (f32, f32) = (136.0, 84.0);
/// The foot of a monitor or the lower half of a laptop.
const FOOT: f32 = 14.0;
const NAME: f32 = 22.0;
const NAME_WIDTH: f32 = 112.0;
const GAP: f32 = 18.0;

/// Where a display is drawn. The foot and the name come below `height`.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Drawn {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
}

/// The drawing of all displays.
struct Desk {
    displays: Vec<Drawn>,
    /// The space for each name.
    name: f32,
    width: f32,
    height: f32,
}

/// Puts the displays where they really are, with some space between them for feet and names. If two
/// show the same, all of them stand in one row.
fn arrange(outputs: &[Output], limit: f32) -> Desk {
    let count = outputs.len().max(1) as f32;
    let name = NAME_WIDTH
        .min((limit - GAP * (count - 1.0)) / count)
        .floor();
    let rects: Vec<(f32, f32, f32, f32)> = outputs
        .iter()
        .map(|output| {
            (
                output.x as f32,
                output.y as f32,
                output.width.max(1) as f32,
                output.height.max(1) as f32,
            )
        })
        .collect();
    let widest = rects.iter().map(|rect| rect.2).fold(1.0, f32::max);
    let tallest = rects.iter().map(|rect| rect.3).fold(1.0, f32::max);
    let mut scale = (SCREEN.0 / widest).min(SCREEN.1 / tallest);
    let overlap = |a: usize, b: usize| {
        let ((ax, ay, aw, ah), (bx, by, bw, bh)) = (rects[a], rects[b]);
        a != b
            && ax + 1.0 < bx + bw
            && bx + 1.0 < ax + aw
            && ay + 1.0 < by + bh
            && by + 1.0 < ay + ah
    };
    let all = 0..rects.len();
    let in_a_row = all.clone().any(|a| all.clone().any(|b| overlap(a, b)));
    // Whether the first display is completely left of the second, or above it.
    let left = |a: usize, b: usize| {
        if in_a_row {
            a < b
        } else {
            a != b && rects[a].0 + rects[a].2 <= rects[b].0 + 1.0
        }
    };
    let above =
        |a: usize, b: usize| !in_a_row && a != b && rects[a].1 + rects[a].3 <= rects[b].1 + 1.0;
    let place = |scale: f32| -> Vec<Drawn> {
        let extra = |index: usize| (name - rects[index].2 * scale).max(0.0);
        let mut order: Vec<usize> = all.clone().collect();
        order.sort_by(|a, b| rects[*a].0.total_cmp(&rects[*b].0));
        if in_a_row {
            order.sort_unstable();
        }
        let mut shift_x = vec![0.0_f32; rects.len()];
        for (position, &index) in order.iter().enumerate() {
            for &other in &order[..position] {
                if left(other, index) {
                    let own = if in_a_row {
                        rects[other].2 * scale
                    } else {
                        0.0
                    };
                    shift_x[index] = shift_x[index].max(shift_x[other] + extra(other) + own + GAP);
                }
            }
        }
        order.sort_by(|a, b| rects[*a].1.total_cmp(&rects[*b].1));
        let mut shift_y = vec![0.0_f32; rects.len()];
        for (position, &index) in order.iter().enumerate() {
            for &other in &order[..position] {
                if above(other, index) {
                    shift_y[index] = shift_y[index].max(shift_y[other] + FOOT + NAME + GAP / 2.0);
                }
            }
        }
        let mut drawn: Vec<Drawn> = all
            .clone()
            .map(|index| {
                let (x, y, width, height) = rects[index];
                let height = (height * scale).round();
                Drawn {
                    x: if in_a_row { 0.0 } else { x * scale } + shift_x[index] + extra(index) / 2.0,
                    y: if in_a_row {
                        (tallest * scale).round() - height
                    } else {
                        y * scale + shift_y[index]
                    },
                    width: (width * scale).round(),
                    height,
                }
            })
            .collect();
        let start = |index: usize, drawn: &Drawn| drawn.x - extra(index) / 2.0;
        let min_x = drawn
            .iter()
            .enumerate()
            .map(|(index, drawn)| start(index, drawn))
            .fold(f32::INFINITY, f32::min);
        let min_y = drawn
            .iter()
            .map(|drawn| drawn.y)
            .fold(f32::INFINITY, f32::min);
        for drawn in &mut drawn {
            drawn.x = (drawn.x - min_x).round();
            drawn.y = (drawn.y - min_y).round();
        }
        drawn
    };
    let right = |drawn: &Drawn| drawn.x + drawn.width / 2.0 + drawn.width.max(name) / 2.0;
    let width = |drawn: &[Drawn]| drawn.iter().map(right).fold(0.0, f32::max);
    let mut displays = place(scale);
    for _ in 0..12 {
        if width(&displays) <= limit {
            break;
        }
        scale *= 0.85;
        displays = place(scale);
    }
    let bottoms = displays.iter().map(|drawn| drawn.y + drawn.height);
    let height = bottoms.fold(0.0, f32::max) + FOOT + NAME;
    Desk {
        name,
        width: width(&displays),
        height,
        displays,
    }
}

impl Settings {
    pub fn displays(&self, collection: &Collection, width: f32, cx: &Context<Self>) -> Option<Div> {
        let p = self.palette;
        let outputs = &self.data.outputs;
        if outputs.is_empty() {
            return None;
        }
        let desk = arrange(outputs, width);
        let open = outputs
            .iter()
            .zip(&desk.displays)
            .find(|(output, _)| self.open == Open::Display(output.id.clone()));
        let middle = open.map(|(_, drawn)| drawn.x + drawn.width / 2.0);
        let options = open.map(|(output, _)| {
            self.display_options(collection, output, middle.unwrap_or_default(), cx)
        });
        Some(
            column()
                .gap(px(8.0))
                .child(
                    row()
                        .child(label("Desktops", p).flex_1())
                        .child(self.switch_to(collection, cx))
                        .child(icon_button(
                            "desktops-menu",
                            "More for desktops",
                            Symbol::Dots,
                            p,
                            cx,
                            |me, place, window, cx| {
                                let action = |name: &'static str, command: UiCommand| {
                                    MenuItem::new(name, move |me: &mut Self, _, _| {
                                        me.send(command.clone());
                                    })
                                };
                                let items = vec![
                                    action(
                                        "Refresh Displays",
                                        UiCommand::CollectionRefreshDisplays,
                                    )
                                    .enabled(me.data.ready),
                                    action(
                                        "Reset Desktop Numbers",
                                        UiCommand::CollectionResetAssignments,
                                    )
                                    .enabled(me.data.ready),
                                    action(
                                        "Match Desktops to Collections",
                                        UiCommand::CollectionEqualize,
                                    )
                                    .enabled(me.data.ready),
                                    action(
                                        "Open KDE Virtual Desktops",
                                        UiCommand::OpenKcm {
                                            panel: "kcm_kwin_virtualdesktops".to_string(),
                                        },
                                    )
                                    .separated(),
                                ];
                                let name = "More for desktops";
                                me.open_menu("desktops-menu", name, place, items, window, cx);
                            },
                        )),
                )
                .child(
                    div()
                        .relative()
                        .w(px(desk.width))
                        .h(px(desk.height))
                        .children(outputs.iter().zip(&desk.displays).map(|(output, place)| {
                            self.display(collection, output, *place, desk.name, cx)
                        })),
                )
                .children(options),
        )
    }

    /// The desktop that a collection shows on a display, and its number.
    fn desktop_on(&self, collection: &Collection, output: &Output) -> (String, Option<usize>) {
        let own = collection
            .assignments
            .get(&output.id)
            .filter(|_| self.data.independent);
        let id = own.unwrap_or(&collection.desktop);
        let mut desktops = self.data.desktops.iter();
        let number = desktops.position(|desktop| desktop.id == *id);
        let name = number.map_or_else(
            || "no desktop".to_owned(),
            |index| self.data.desktops[index].name.clone(),
        );
        (name, number.map(|index| index + 1))
    }

    fn display(
        &self,
        collection: &Collection,
        output: &Output,
        place: Drawn,
        name_width: f32,
        cx: &Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let open = Open::Display(output.id.clone());
        let selected = self.open == open;
        let (desktop, number) = self.desktop_on(collection, output);
        let group = SharedString::from(format!("display-{}", output.id));
        let line = if selected { p.accent } else { p.quiet };
        let built_in = output.built_in;
        let stand = canvas(
            |_, _, _| (),
            move |bounds, (), window, _| {
                let middle = bounds.center().x;
                let top = bounds.origin.y;
                let half = bounds.size.width / 2.0;
                let mut path = PathBuilder::fill();
                let corners = if built_in {
                    let half = half + px(9.0);
                    vec![
                        (-half, px(2.0)),
                        (half, px(2.0)),
                        (half - px(5.0), px(8.0)),
                        (px(5.0) - half, px(8.0)),
                    ]
                } else {
                    let (neck, foot) = (px(7.0), px(18.0));
                    vec![
                        (-neck, px(0.0)),
                        (neck, px(0.0)),
                        (neck, px(7.0)),
                        (foot, px(7.0)),
                        (foot, px(10.0)),
                        (-foot, px(10.0)),
                        (-foot, px(7.0)),
                        (-neck, px(7.0)),
                    ]
                };
                for (index, (x, y)) in corners.into_iter().enumerate() {
                    let corner = point(middle + x, top + y);
                    if index == 0 {
                        path.move_to(corner);
                    } else {
                        path.line_to(corner);
                    }
                }
                path.close();
                if let Ok(path) = path.build() {
                    window.paint_path(path, line);
                }
            },
        );
        let full = place.width.max(name_width);
        control(
            SharedString::from(format!("display-{}", output.id)),
            format!("{}, {desktop}", output.name),
            true,
            if selected {
                Help::None
            } else {
                Help::from(format!(
                    "{} × {}, {desktop}. Click to choose another desktop.",
                    output.width, output.height
                ))
            },
            p,
            cx,
            move |me, _, window, cx| me.toggle_open(open.clone(), window, cx),
        )
        .aria_expanded(selected)
        .group(group.clone())
        .absolute()
        .left(px(place.x + place.width / 2.0 - full / 2.0))
        .top(px(place.y))
        .w(px(full))
        .flex_col()
        .rounded(px(8.0))
        .border_0()
        .child(
            div()
                .w(px(place.width))
                .h(px(place.height))
                .flex()
                .items_center()
                .justify_center()
                .rounded(px(5.0))
                .border(px(if selected { 2.5 } else { 1.5 }))
                .border_color(line)
                .bg(p.accent.alpha(if selected { 0.26 } else { 0.13 }))
                .group_hover(group, move |style| style.bg(p.accent.alpha(0.26)))
                .text_size(px(24.0))
                .font_weight(SEMIBOLD)
                .text_color(p.blue)
                .child(number.map_or_else(|| "?".to_owned(), |number| number.to_string())),
        )
        .child(stand.w(px(place.width)).h(px(FOOT)))
        .child(
            div()
                .w_full()
                .h(px(NAME - 4.0))
                .px(px(4.0))
                .truncate()
                .text_center()
                .text_size(px(12.0))
                .text_color(if selected { p.text } else { p.dim })
                .child(output.name.clone()),
        )
        .into_any_element()
    }

    fn display_options(
        &self,
        collection: &Collection,
        output: &Output,
        middle: f32,
        cx: &Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let independent = self.data.independent;
        let id = collection.id.clone();
        let edit = |field: &'static str| {
            let id = id.clone();
            move |me: &mut Self, value: &str| {
                me.send(UiCommand::CollectionEdit {
                    id: id.clone(),
                    field: field.to_string(),
                    value: value.to_string(),
                });
            }
        };
        let default = chooser(
            format!("base-desktop-{id}"),
            "Desktop",
            &collection.desktop,
            self.data.desktops.clone(),
            Help::None,
            self,
            cx,
            edit("desktop"),
        );
        let mut rows = Vec::new();
        if independent {
            let own = collection.assignments.get(&output.id);
            let choices = std::iter::once(choice("", "Default Desktop"))
                .chain(self.data.desktops.iter().cloned())
                .collect();
            let (id, output) = (id.clone(), output.id.clone());
            rows.push(setting(
                "Desktop on this display",
                chooser(
                    format!("output-{output}-{id}"),
                    "Desktop on this display",
                    own.map_or("", String::as_str),
                    choices,
                    Help::None,
                    self,
                    cx,
                    move |me, desktop| {
                        me.send(UiCommand::CollectionOutput {
                            id: id.clone(),
                            output: output.clone(),
                            desktop: desktop.to_string(),
                        });
                    },
                ),
            ));
            rows.push(setting("Default desktop, also for new displays", default));
        } else {
            rows.push(setting(
                if self.data.outputs.len() > 1 {
                    "Desktop on all displays"
                } else {
                    "Desktop"
                },
                default,
            ));
        }
        let screens = std::iter::once(choice("", "Display of the Active Window"))
            .chain(
                self.data
                    .outputs
                    .iter()
                    .map(|output| choice(output.id.clone(), output.name.clone())),
            )
            .collect();
        rows.push(setting(
            format!("In {}, the switcher appears on", collection.name),
            chooser(
                format!("collection-display-{id}"),
                "The switcher appears on",
                &collection.output,
                screens,
                Help::None,
                self,
                cx,
                edit("output"),
            ),
        ));
        let several = !independent && self.data.outputs.len() > 1;
        let options = column()
            .gap(px(2.0))
            .px(px(4.0))
            .py(px(6.0))
            .children(rows)
            .when(several, |element| {
                element.child(
                    secondary(
                        "KDE switches all displays together. Its settings can change that.",
                        p,
                    )
                    .px(px(10.0))
                    .pb(px(6.0)),
                )
            });
        self.open_box(output.name.clone(), middle, options, cx)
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
        let outputs = [output(0, 360, 1440, 900), output(1440, 0, 2560, 1440)];
        let drawn = arrange(&outputs, 700.0).displays;
        assert!(drawn[0].width < drawn[1].width);
        assert!(drawn[0].x + drawn[0].width + GAP <= drawn[1].x);
        assert!(drawn[0].y > drawn[1].y);
        // One display above the other needs space for its foot and name.
        let outputs = [output(0, 1080, 1920, 1080), output(0, 0, 1920, 1080)];
        let drawn = arrange(&outputs, 700.0).displays;
        assert_eq!(drawn[0].x, drawn[1].x);
        assert!(drawn[1].y + drawn[1].height + FOOT + NAME <= drawn[0].y);
    }

    #[test]
    fn the_drawing_of_many_displays_fits() {
        let many: Vec<_> = (0..7)
            .map(|index| output(index * 2560, 0, 2560, 1440))
            .collect();
        for limit in [580.0, 780.0] {
            assert!(arrange(&many, limit).width <= limit);
        }
        // Displays that show the same stand next to each other.
        let outputs = [output(0, 0, 1920, 1080), output(0, 0, 1280, 800)];
        let same = arrange(&outputs, 700.0).displays;
        assert!(same[0].x + same[0].width < same[1].x);
        assert_eq!(same[0].y + same[0].height, same[1].y + same[1].height);
        assert!(arrange(&[], 700.0).displays.is_empty());
    }
}
