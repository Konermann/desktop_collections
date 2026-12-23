use super::{FieldTarget, Page, Settings, widgets::*};
use crate::platform::{AppFieldValue, Application, Collection, Count, UiCommand};
use crate::style::{BOLD, MEDIUM, Palette, icon};
use gpui::{
    AnyElement, Context, MouseButton, MouseDownEvent, Role, SharedString, Window, div, prelude::*,
    px, rgb,
};

impl Settings {
    pub fn collections(
        &mut self,
        width: f32,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let collection = self
            .data
            .collections
            .iter()
            .find(|entry| entry.id == self.collection)
            .cloned();
        let id = self.collection.clone();
        let index = self
            .data
            .collections
            .iter()
            .position(|entry| entry.id == id)
            .unwrap_or(0);
        let desktops_snapshot = self.data.desktops.clone();
        let outputs_snapshot = self.data.outputs.clone();
        let independent = self.data.independent;
        let desktop_name = move |desktop_id: &str| -> String {
            desktops_snapshot
                .iter()
                .find(|desk| desk.id == desktop_id)
                .map_or_else(|| "Unavailable".to_owned(), |desk| desk.name.clone())
        };
        let summary_for = |entry: &Collection| -> String {
            if !independent || entry.assignments.is_empty() {
                desktop_name(&entry.desktop)
            } else {
                outputs_snapshot
                    .iter()
                    .map(|output| {
                        let desktop = entry
                            .assignments
                            .get(&output.id)
                            .map_or(entry.desktop.as_str(), String::as_str);
                        desktop_name(desktop)
                    })
                    .collect::<Vec<_>>()
                    .join(" + ")
            }
        };
        let detail_summary_for = |entry: &Collection| -> String {
            if !independent || outputs_snapshot.is_empty() {
                format!("Desktop: {}", desktop_name(&entry.desktop))
            } else {
                outputs_snapshot
                    .iter()
                    .map(|output| {
                        let desktop = entry
                            .assignments
                            .get(&output.id)
                            .map_or(entry.desktop.as_str(), String::as_str);
                        format!("{}: {}", output.name, desktop_name(desktop))
                    })
                    .collect::<Vec<_>>()
                    .join("\n")
            }
        };

        let collections_list = self.data.collections.clone();
        let active_id = self.data.active.clone();
        let renaming_id = self.renaming_collection.clone();
        let mut table_rows = Vec::with_capacity(collections_list.len());
        for entry in &collections_list {
            let chosen = entry.id == self.collection;
            let active = entry.id == active_id;
            let is_renaming = renaming_id.as_deref() == Some(entry.id.as_str());
            let pressed_id = entry.id.clone();
            let clicked_id = entry.id.clone();
            let summary_text = summary_for(entry);
            let full_summary = detail_summary_for(entry);
            let name_cell: AnyElement = if is_renaming {
                let inline = self.text_input(
                    format!("inline-rename-{}", entry.id),
                    FieldTarget::InlineCollectionName(entry.id.clone()),
                    &entry.name,
                    "Rename collection",
                    "Collection name",
                    Some("Press Enter to save or Escape to cancel.".into()),
                    false,
                    true,
                    window,
                    cx,
                );
                div()
                    .w(gpui::relative(0.52))
                    .pr(px(4.0))
                    .child(inline)
                    .into_any_element()
            } else {
                div()
                    .id(format!("collection-name-{}", entry.id))
                    .w(gpui::relative(0.52))
                    .truncate()
                    .font_weight(BOLD)
                    .tooltip(tooltip_view(
                        "Double-click to rename. Use ↑ and ↓ to reorder collections.",
                        p,
                    ))
                    .child(format!("{}{}", if active { "●  " } else { "" }, entry.name))
                    .into_any_element()
            };
            table_rows.push(
                div()
                    .id(format!("collection-{}", entry.id))
                    .role(Role::ListBoxOption)
                    .aria_label(entry.name.clone())
                    .aria_selected(chosen)
                    .tab_index(0)
                    .cursor_pointer()
                    .w_full()
                    .h(px(31.0))
                    .px(px(8.0))
                    .gap(px(8.0))
                    .flex()
                    .items_center()
                    .border_1()
                    .border_color(rgb(0).alpha(0.0))
                    .focus_visible(move |style| style.border_color(p.blue))
                    .bg(if chosen { p.hover } else { p.well })
                    .when(!chosen, move |el| el.hover(move |style| style.bg(p.raised)))
                    .on_mouse_down(
                        MouseButton::Left,
                        cx.listener(move |me, event: &MouseDownEvent, window, cx| {
                            if event.click_count >= 2 {
                                me.start_collection_rename(pressed_id.clone(), window, cx);
                                window.prevent_default();
                                cx.stop_propagation();
                            } else {
                                me.select_collection(&pressed_id, cx);
                            }
                        }),
                    )
                    // Also covers Enter and Space on a focused row.
                    .on_click(cx.listener(move |me, _, _, cx| {
                        me.select_collection(&clicked_id, cx);
                    }))
                    .child(name_cell)
                    .child(
                        div()
                            .id(format!("collection-set-{}", entry.id))
                            .flex_1()
                            .min_w_0()
                            .truncate()
                            .text_color(p.dim)
                            .tooltip(tooltip_view(full_summary, p))
                            .child(summary_text),
                    ),
            );
        }

        let rename_id = id.clone();
        let left = column()
            .flex_1()
            .min_w_0()
            .gap(px(10.0))
            .child(
                row()
                    .flex_wrap()
                    .gap(px(6.0))
                    .child(
                        command(
                            "collection-new",
                            "＋",
                            self.data.ready,
                            UiCommand::CollectionAdd,
                            self,
                            cx,
                        )
                        .aria_label("Add collection")
                        .tooltip(tooltip_view(
                            "Add a desktop collection using the next default desktop mapping.",
                            p,
                        )),
                    )
                    .child(
                        button(
                            "collection-delete",
                            "Remove collection",
                            self.confirmation == "collection",
                            self.data.collections.len() > 1,
                            p,
                            cx,
                            move |me, _, cx| {
                                if me.confirmation == "collection" {
                                    me.send(UiCommand::CollectionRemove {
                                        id: me.collection.clone(),
                                    });
                                    me.confirmation.clear();
                                } else {
                                    me.confirmation = "collection".to_owned();
                                }
                                cx.notify();
                            },
                        )
                        .tooltip(tooltip_view("Delete the selected desktop collection.", p))
                        .child(if self.confirmation == "collection" {
                            "Confirm removal"
                        } else {
                            "−"
                        }),
                    )
                    .child(
                        button(
                            "collection-rename",
                            "Rename collection",
                            false,
                            collection.is_some(),
                            p,
                            cx,
                            move |me, window, cx| {
                                me.start_collection_rename(rename_id.clone(), window, cx);
                            },
                        )
                        .tooltip(tooltip_view(
                            "Rename the selected collection. You can also double-click its name.",
                            p,
                        ))
                        .child("✎"),
                    )
                    .child(
                        command(
                            "collection-up",
                            "↑",
                            collection.is_some() && index > 0,
                            UiCommand::CollectionReorder {
                                id: id.clone(),
                                offset: -1,
                            },
                            self,
                            cx,
                        )
                        .aria_label("Move collection up")
                        .tooltip(tooltip_view("Move the selected collection up.", p)),
                    )
                    .child(
                        command(
                            "collection-down",
                            "↓",
                            collection.is_some() && index + 1 < self.data.collections.len(),
                            UiCommand::CollectionReorder {
                                id: id.clone(),
                                offset: 1,
                            },
                            self,
                            cx,
                        )
                        .aria_label("Move collection down")
                        .tooltip(tooltip_view("Move the selected collection down.", p)),
                    )
                    .child(div().w(px(1.0)).h(px(19.0)).bg(p.line))
                    .child(
                        command(
                            "collection-refresh-displays",
                            "↻",
                            self.data.ready,
                            UiCommand::CollectionRefreshDisplays,
                            self,
                            cx,
                        )
                        .aria_label("Refresh displays")
                        .tooltip(tooltip_view(
                            "Rescan connected displays and add missing display assignments.",
                            p,
                        )),
                    )
                    .child(
                        command(
                            "collection-reset-assignments",
                            "↺",
                            self.data.ready && !self.data.collections.is_empty(),
                            UiCommand::CollectionResetAssignments,
                            self,
                            cx,
                        )
                        .aria_label("Reset desktop assignments")
                        .tooltip(tooltip_view(
                            "Reset all desktop assignments from the current collection count and KWin virtual desktop order.",
                            p,
                        )),
                    )
                    .child(
                        command(
                            "collection-equalize",
                            "⊞",
                            self.data.ready && !self.data.collections.is_empty(),
                            UiCommand::CollectionEqualize,
                            self,
                            cx,
                        )
                        .aria_label("Match virtual desktops to collections")
                        .tooltip(tooltip_view(
                            "Create or remove KWin virtual desktops to match your collection count, then reset desktop assignments. Removing a desktop moves its windows to a remaining desktop.",
                            p,
                        )),
                    )
                    .child(
                        command(
                            "collection-restore",
                            "↩",
                            self.data.ready,
                            UiCommand::CollectionRestore,
                            self,
                            cx,
                        )
                        .aria_label("Restore active collection")
                        .tooltip(tooltip_view(
                            "Reapply the active collection's virtual desktop assignments.",
                            p,
                        )),
                    )
                    .child(
                        command(
                            "collection-kcm",
                            "▦",
                            true,
                            UiCommand::OpenKcm {
                                panel: "kcm_kwin_virtualdesktops".to_string(),
                            },
                            self,
                            cx,
                        )
                        .aria_label("Open KDE Virtual Desktops")
                        .tooltip(tooltip_view(
                            "Open KDE Plasma's Virtual Desktops settings.",
                            p,
                        )),
                    ),
            )
            .child(
                column()
                    .id("collection-table")
                    .gap(px(0.0))
                    .bg(p.well)
                    .border_1()
                    .border_color(p.line)
                    .min_h(px(if width > 680.0 { 345.0 } else { 160.0 }))
                    .max_h(px(420.0))
                    .overflow_y_scroll()
                    .child(
                        row()
                            .h(px(28.0))
                            .px(px(8.0))
                            .border_b_1()
                            .border_color(p.line)
                            .font_weight(BOLD)
                            .text_size(px(11.0))
                            .child(div().w(gpui::relative(0.52)).child("Collection"))
                            .child("Desktop Set"),
                    )
                    .children(table_rows),
            );

        let editor = collection.map(|entry| {
            let id = entry.id.clone();
            let desktop_id = id.clone();
            let outputs: Vec<_> = std::iter::once(choice("", "Follow the active window"))
                .chain(
                    self.data
                        .outputs
                        .iter()
                        .map(|output| choice(output.id.clone(), output.name.clone())),
                )
                .collect();
            let default_label = if self.data.independent {
                "Default desktop"
            } else {
                "Shared desktop"
            };
            let name_input = self.text_input(
                format!("name-{id}"),
                FieldTarget::CollectionName(id.clone()),
                &entry.name,
                "Collection name",
                "Collection name",
                Some("Rename this collection. Press Enter or click outside to save.".into()),
                false,
                false,
                window,
                cx,
            );
            let output_rows: Vec<_> = self
                .data
                .outputs
                .iter()
                .enumerate()
                .map(|(index, output)| {
                    let collection_id = id.clone();
                    let output_id = output.id.clone();
                    let assigned = entry.assignments.get(&output.id).map_or("", String::as_str);
                    let choices = std::iter::once(choice("", "Use default desktop"))
                        .chain(self.data.desktops.iter().cloned())
                        .collect();
                    let output_tip = format!(
                        "Desktop to switch {} to when {} is applied.",
                        output.name, entry.name
                    );
                    row()
                        .items_start()
                        .child(
                            div()
                                .id(format!("output-label-{}", output.id))
                                .w(px(108.0))
                                .flex_shrink_0()
                                .flex()
                                .flex_col()
                                .tooltip(tooltip_view(
                                    format!(
                                        "{} ({}×{} logical)",
                                        output.name, output.width, output.height
                                    ),
                                    p,
                                ))
                                .child(
                                    row()
                                        .gap(px(5.0))
                                        .child(
                                            div()
                                                .rounded(px(7.0))
                                                .bg(p.accent)
                                                .text_color(rgb(0xffffff))
                                                .w(px(17.0))
                                                .text_center()
                                                .text_size(px(9.0))
                                                .font_weight(BOLD)
                                                .child((index + 1).to_string()),
                                        )
                                        .child(
                                            div()
                                                .truncate()
                                                .font_weight(BOLD)
                                                .child(output.name.clone()),
                                        ),
                                )
                                .child(secondary(
                                    if output.scale > 0.0 {
                                        format!("{}×", output.scale)
                                    } else {
                                        "Scale unavailable".into()
                                    },
                                    p,
                                )),
                        )
                        .child(if self.data.independent {
                            chooser(
                                format!("output-{}-{id}", output.id),
                                format!("Desktop for {}", output.name),
                                output_tip,
                                assigned,
                                choices,
                                true,
                                self,
                                cx,
                                move |me, desktop, _| {
                                    me.send(UiCommand::CollectionOutput {
                                        id: collection_id.clone(),
                                        output: output_id.clone(),
                                        desktop: desktop.to_string(),
                                    });
                                },
                            )
                        } else {
                            secondary(format!("{} · shared desktop", output.desktop), p)
                                .into_any_element()
                        })
                })
                .collect();

            column()
                .flex_1()
                .min_w_0()
                .gap(px(10.0))
                .child(heading(format!("Desktop Assignment: {}", entry.name)))
                .child(
                    row()
                        .child(div().w(px(108.0)).child("Collection name"))
                        .child(name_input),
                )
                .child(
                    row()
                        .items_start()
                        .child(div().w(px(108.0)).pt(px(3.0)).child(default_label))
                        .child(chooser(
                            format!("base-desktop-{id}"),
                            default_label,
                            "Virtual desktop to switch to when the selected collection is applied.",
                            &entry.desktop,
                            self.data.desktops.clone(),
                            true,
                            self,
                            cx,
                            move |me, desktop, _| {
                                me.send(UiCommand::CollectionEdit {
                                    id: desktop_id.clone(),
                                    field: "desktop".to_string(),
                                    value: desktop.to_string(),
                                });
                            },
                        )),
                )
                .children(output_rows)
                .child(
                    row()
                        .items_start()
                        .child(div().w(px(108.0)).pt(px(3.0)).child("Switcher output"))
                        .child(chooser(
                            format!("collection-display-{id}"),
                            "Switcher output",
                            "Choose which display shows the switcher overlay when this collection is active.",
                            &entry.output,
                            outputs,
                            true,
                            self,
                            cx,
                            move |me, value, _| {
                                me.send(UiCommand::CollectionEdit {
                                    id: id.clone(),
                                    field: "output".to_string(),
                                    value: value.to_string(),
                                });
                            },
                        )),
                )
                .child(
                    row()
                        .pt(px(4.0))
                        .gap(px(7.0))
                        .child(
                            command(
                                "collection-prev",
                                "‹",
                                self.data.ready,
                                UiCommand::CollectionStep { offset: -1 },
                                self,
                                cx,
                            )
                            .aria_label("Previous collection")
                            .tooltip(tooltip_view("Apply the previous desktop collection.", p)),
                        )
                        .child(
                            command(
                                "collection-apply",
                                "▶  Apply Collection",
                                self.data.ready,
                                UiCommand::CollectionApply {
                                    id: entry.id.clone(),
                                },
                                self,
                                cx,
                            )
                            .tooltip(tooltip_view(
                                "Switch every display to the desktop assigned by this collection.",
                                p,
                            )),
                        )
                        .child(
                            command(
                                "collection-next",
                                "›",
                                self.data.ready,
                                UiCommand::CollectionStep { offset: 1 },
                                self,
                                cx,
                            )
                            .aria_label("Next collection")
                            .tooltip(tooltip_view("Apply the next desktop collection.", p)),
                        ),
                )
                .when(self.data.out_of_sync, |element| {
                    element.child(secondary(
                        "The current desktops differ from the active collection.",
                        p,
                    ))
                })
                .into_any_element()
        });
        // A new user would otherwise press the key in vain.
        let hint = (self.data.ready && !self.data.options.shortcuts_enabled).then(|| {
            let key = self.switcher_key();
            section(p)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .child(format!(
                    "The shortcuts are off. Turn them on to open the switcher with {key}."
                ))
                .child(
                    button(
                        "set-up-shortcuts",
                        "Set Up Shortcuts",
                        true,
                        true,
                        p,
                        cx,
                        |me, window, cx| {
                            me.page(Page::Shortcuts, window, cx);
                            me.focus.focus(window, cx);
                        },
                    )
                    .child("Set Up Shortcuts"),
                )
        });
        let content = row()
            .when(width < 680.0, |content| content.flex_col().items_stretch())
            .items_start()
            .gap(px(18.0))
            .child(left)
            .when_some(editor, |content, editor| content.child(editor))
            .when(!self.data.ready, |content| {
                content.child(secondary(
                    "Waiting for KWin and the application catalog.",
                    p,
                ))
            });
        column()
            .gap(px(14.0))
            .children(hint)
            .child(content)
            .into_any_element()
    }

    pub fn apps(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let query = self.app_filter.to_lowercase();
        let editable = self
            .data
            .apps
            .iter()
            .find(|app| app.id == self.inspected_app)
            .cloned();
        let inspector = editable.map(|app| self.app_details(&app, window, cx));
        let filter_input = self.text_input(
            "app-filter".to_owned(),
            FieldTarget::AppFilter,
            &self.app_filter.clone(),
            "Find apps",
            "Filter apps",
            Some("Filter available applications by name or desktop entry ID.".into()),
            true,
            false,
            window,
            cx,
        );

        let apps: Vec<_> = self
            .data
            .apps
            .iter()
            .filter(|app| {
                app.rule.editable
                    && !app.rule.blocked
                    && (self.installed_apps || app.running)
                    && (query.is_empty()
                        || app.name.to_lowercase().contains(&query)
                        || app.id.to_lowercase().contains(&query))
            })
            .take(48)
            .collect();
        let targets: Vec<(&str, &str, String)> = [
            (
                "@quick",
                "Every Collection (Quick Access)",
                "Add highlighted apps to the Quick Access row. Independent from individual collection assignments."
                    .to_owned(),
            ),
            (
                "@search",
                "Search Only",
                "Make highlighted apps available from any collection while typing in the switcher, without showing them in normal rows."
                    .to_owned(),
            ),
        ]
        .into_iter()
        .chain(self.data.collections.iter().map(|entry| {
            (
                entry.id.as_str(),
                entry.name.as_str(),
                format!("Assign highlighted apps to {}.", entry.name),
            )
        }))
        .collect();
        let chosen_targets: Vec<_> = self
            .targets
            .iter()
            .filter(|entry| !entry.starts_with('@'))
            .cloned()
            .collect();

        let mut assignments = section(p)
            .child(heading("Switcher App Collections"))
            .child(secondary(
                "Choose apps and assign them to Quick Access, Search Only, or one or more collections.",
                p,
            ))
            .child(
                row()
                    .flex_wrap()
                    .gap(px(6.0))
                    .child(
                        button(
                            "apps-highlight-all",
                            "Toggle All",
                            false,
                            !apps.is_empty(),
                            p,
                            cx,
                            {
                                let ids: Vec<_> = apps.iter().map(|app| app.id.clone()).collect();
                                move |me, _, cx| {
                                    if ids.iter().all(|id| me.highlights.contains(id)) {
                                        for id in &ids {
                                            me.highlights.remove(id);
                                        }
                                    } else {
                                        me.highlights.extend(ids.iter().cloned());
                                    }
                                    cx.notify();
                                }
                            },
                        )
                        .tooltip(tooltip_view(
                            "Highlight or clear all apps currently shown in the grid below.",
                            p,
                        ))
                        .child("Toggle All"),
                    )
                    .child(
                        command(
                            "apps-add-selected",
                            "Add Highlighted",
                            !self.highlights.is_empty() && !self.targets.is_empty(),
                            UiCommand::AppAssignMany {
                                apps: self.highlights.iter().cloned().collect(),
                                collections: chosen_targets,
                                quick: self.targets.contains("@quick"),
                                search_only: self.targets.contains("@search"),
                            },
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "Assign every highlighted app to the selected destination buttons.",
                            p,
                        )),
                    )
                    .child(
                        button(
                            "apps-clear",
                            "Clear Highlights",
                            false,
                            !self.highlights.is_empty(),
                            p,
                            cx,
                            |me, _, cx| {
                                me.highlights.clear();
                                cx.notify();
                            },
                        )
                        .tooltip(tooltip_view("Clear all highlighted apps in the grid.", p))
                        .child("Clear Highlights"),
                    )
                    .child(
                        command(
                            "apps-refresh",
                            "Refresh Apps",
                            true,
                            UiCommand::RefreshApps,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "Rescan running and installed applications available to the switcher.",
                            p,
                        )),
                    )
                    .child(
                        button(
                            "apps-inspect",
                            "Edit App",
                            false,
                            self.highlights.len() == 1,
                            p,
                            cx,
                            |me, _, cx| {
                                if let Some(id) = me.highlights.first() {
                                    me.inspect_app(id.clone(), cx);
                                }
                            },
                        )
                        .tooltip(tooltip_view(
                            "Inspect and edit the display name, window match, and rules for the highlighted app.",
                            p,
                        ))
                        .child("Edit App"),
                    )
                    .child(
                        button(
                            "apps-catalog",
                            "Include Installed Apps",
                            self.installed_apps,
                            true,
                            p,
                            cx,
                            |me, _, cx| {
                                me.installed_apps = !me.installed_apps;
                                cx.notify();
                            },
                        )
                        .tooltip(tooltip_view(
                            "Switch between currently running apps and all installed desktop applications.",
                            p,
                        ))
                        .child(if self.installed_apps {
                            "Installed and running"
                        } else {
                            "Running apps"
                        }),
                    )
                    .child(div().w(px(182.0)).child(filter_input)),
            )
            .child(row().gap(px(7.0)).flex_wrap().children(targets.into_iter().map(
                |(id, name, tip)| {
                    let on = self.targets.contains(id);
                    let key = id.to_owned();
                    button(
                        format!("target-{id}"),
                        name.to_string(),
                        on,
                        true,
                        p,
                        cx,
                        move |me, _, cx| {
                            if !me.targets.remove(&key) {
                                me.targets.insert(key.clone());
                            }
                            cx.notify();
                        },
                    )
                    .aria_selected(on)
                    .tooltip(tooltip_view(tip, p))
                    .child(name.to_string())
                },
            )))
            .child(
                row()
                    .flex_wrap()
                    .items_start()
                    .gap(px(9.0))
                    .children(apps.iter().map(|app| {
                        let id = app.id.clone();
                        let inspect_id = app.id.clone();
                        let tip = format!(
                            "Click to highlight {} for batch assignment. Double-click to edit.\n{}",
                            app.name, app.id
                        );
                        app_tile(
                            "candidate",
                            app,
                            self.highlights.contains(&id),
                            tip,
                            self,
                            cx,
                            move |me, click_count, cx| {
                                if click_count >= 2 {
                                    me.inspect_app(inspect_id.clone(), cx);
                                } else {
                                    if !me.highlights.remove(&id) {
                                        me.highlights.insert(id.clone());
                                    }
                                    cx.notify();
                                }
                            },
                        )
                    })),
            )
            .when(apps.is_empty(), |element| {
                element.child(secondary("No apps match this view.", p))
            })
            .when(apps.len() == 48, |element| {
                element.child(secondary(
                    "Filter by name or desktop entry to find more apps.",
                    p,
                ))
            })
            .child(membership(
                "quick",
                "Every Collection (Quick Access)",
                self.data.apps.iter().filter(|app| app.rule.quick),
                self,
                cx,
            ))
            .child(membership(
                "search",
                "Search Only",
                self.data.apps.iter().filter(|app| app.rule.search_only),
                self,
                cx,
            ));
        for collection in &self.data.collections {
            assignments = assignments.child(membership(
                &collection.id,
                &collection.name,
                self.data
                    .apps
                    .iter()
                    .filter(|app| app.rule.collections.contains(&collection.id)),
                self,
                cx,
            ));
        }
        let window_policy = |key: &'static str,
                             name: &'static str,
                             text: &'static str,
                             is_on: fn(&Application) -> bool| {
            let tiles = self
                .data
                .apps
                .iter()
                .filter(|app| {
                    app.rule.editable
                        && !app.rule.blocked
                        && (app.running
                            || app.configured
                            || apps.iter().any(|entry| entry.id == app.id))
                })
                .take(72)
                .map(|app| {
                    let id = app.id.clone();
                    let checked = is_on(app);
                    let tip = if checked {
                        format!("{}\n{}\nClick to turn off {name}.", app.name, app.id)
                    } else {
                        format!("{}\n{}\nClick to enable {name}.", app.name, app.id)
                    };
                    app_tile(key, app, checked, tip, self, cx, move |me, _, _| {
                        me.send(UiCommand::AppEdit {
                            id: id.clone(),
                            field: key.to_string(),
                            value: AppFieldValue::Bool(!checked),
                        });
                    })
                });
            section(p)
                .child(heading(name))
                .child(secondary(text, p))
                .child(row().flex_wrap().items_start().gap(px(9.0)).children(tiles))
        };
        column()
            .gap(px(12.0))
            .when_some(inspector, |element, panel| element.child(panel))
            .child(assignments)
            .child(window_policy(
                "perCollection",
                "Window per Collection",
                "Open or select a separate app window for each collection.",
                |app| app.rule.per_collection,
            ))
            .child(window_policy(
                "allDesktops",
                "All Desktops",
                "Treat open windows as local in every collection. Use Ctrl+P in the switcher to pin an actual KWin window.",
                |app| app.rule.all_desktops,
            ))
            .child(section(p).child(membership(
                "configured",
                "Configured Apps",
                self.data
                    .apps
                    .iter()
                    .filter(|app| app.configured && !app.rule.blocked),
                self,
                cx,
            )))
            .child(section(p).child(membership(
                "hidden",
                "Hidden Switcher Apps",
                self.data.apps.iter().filter(|app| app.rule.blocked),
                self,
                cx,
            )))
            .into_any_element()
    }

    fn inspect_app(&mut self, id: String, cx: &mut Context<Self>) {
        self.inspected_app = id;
        self.scroll.set_offset(gpui::point(px(0.0), px(0.0)));
        cx.notify();
    }

    fn app_details(
        &mut self,
        app: &Application,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let id = app.id.clone();
        let action_id = id.clone();
        let alias_input = self.text_input(
            format!("alias-{id}"),
            FieldTarget::AppAlias(id.clone()),
            &app.rule.name,
            "Display name",
            "Use desktop entry name",
            Some("Custom display name shown in the switcher and Settings. Leave empty to use the desktop entry name.".into()),
            false,
            false,
            window,
            cx,
        );
        let match_input = app.launchable.then(|| {
            self.text_input(
                format!("match-{id}"),
                FieldTarget::AppMatch(id.clone()),
                &app.rule.identity_match,
                "Window identity match",
                "Match an app ID or XWayland class",
                Some("Override the Wayland app_id or XWayland StartupWMClass used to match windows to this desktop entry.".into()),
                false,
                false,
                window,
                cx,
            )
        });
        section(p)
            .child(
                row()
                    .justify_between()
                    .child(
                        row()
                            .child(icon(&self.theme, &app.icon, &app.name, 32.0, 1.0, p))
                            .child(
                                column()
                                    .gap(px(2.0))
                                    .child(heading(app.name.clone()))
                                    .child(secondary(app.id.clone(), p)),
                            ),
                    )
                    .child(
                        button(
                            "app-inspector-done",
                            "Done",
                            false,
                            true,
                            p,
                            cx,
                            |me, _, cx| {
                                me.inspected_app.clear();
                                cx.notify();
                            },
                        )
                        .tooltip(tooltip_view("Close the app inspector.", p))
                        .child("Done"),
                    ),
            )
            .child(
                row()
                    .child(div().w(px(135.0)).child("Display name"))
                    .child(alias_input),
            )
            .when_some(match_input, |element, field| {
                element.child(
                    row()
                        .child(div().w(px(135.0)).child("Window identity match"))
                        .child(field),
                )
            })
            .when(app.launchable, |element| {
                element.child(
                    row()
                        .items_start()
                        .child(div().w(px(135.0)).child("New-window action"))
                        .child(chooser(
                            format!("action-{id}"),
                            "New-window action",
                            "Choose which desktop-entry action opens a fresh window for Window per Collection.",
                            &app.rule.new_window_action,
                            app.rule.actions.clone(),
                            true,
                            self,
                            cx,
                            move |me, value, _| {
                                me.send(UiCommand::AppEdit {
                                    id: action_id.clone(),
                                    field: "newWindowAction".to_string(),
                                    value: AppFieldValue::Text(value.to_string()),
                                });
                            },
                        )),
                )
            })
            .child(row().flex_wrap().children(
                [
                    (
                        "quick",
                        "Quick Access",
                        app.rule.quick,
                        "Show this app in the Quick Access row across every collection.",
                    ),
                    (
                        "searchOnly",
                        "Search Only",
                        app.rule.search_only,
                        "Find this app when typing in the switcher without showing it in normal rows.",
                    ),
                    (
                        "blocked",
                        "Hide from Switcher",
                        app.rule.blocked,
                        "Exclude this app from all switcher rows and search results.",
                    ),
                    (
                        "perCollection",
                        "Window per Collection",
                        app.rule.per_collection,
                        "Keep a separate window of this app for each collection.",
                    ),
                    (
                        "allDesktops",
                        "All Desktops",
                        app.rule.all_desktops,
                        "Treat open windows of this app as local in every collection.",
                    ),
                ]
                .into_iter()
                .map(|(field, name, on, tip)| {
                    toggle(
                        format!("app-{field}"),
                        name,
                        on,
                        true,
                        UiCommand::AppEdit {
                            id: id.clone(),
                            field: field.to_string(),
                            value: AppFieldValue::Bool(!on),
                        },
                        self,
                        cx,
                    )
                    .tooltip(tooltip_view(tip, p))
                }),
            ))
            .child(
                row().flex_wrap().children(self.data.collections.iter().map(|collection| {
                    let on = app.rule.collections.contains(&collection.id);
                    let tip = format!("Assign {} to {}.", app.name, collection.name);
                    toggle(
                        format!("app-collection-{}", collection.id),
                        collection.name.clone(),
                        on,
                        true,
                        UiCommand::AppAssign {
                            app: id.clone(),
                            collection: collection.id.clone(),
                            on: !on,
                        },
                        self,
                        cx,
                    )
                    .tooltip(tooltip_view(tip, p))
                })),
            )
            .into_any_element()
    }

    pub fn activity(&self, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let usage = &self.data.usage;
        column()
            .gap(px(11.0))
            .child(
                row()
                    .justify_between()
                    .child(
                        option_toggle(
                            "track",
                            "Record App Usage Locally",
                            self.data.options.track,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "Record bounded app activation totals locally. Raw app identifiers and event-level history are not stored.",
                            p,
                        )),
                    )
                    .child(
                        row()
                            .child(
                                command(
                                    "usage-refresh",
                                    "↻",
                                    true,
                                    UiCommand::RefreshUsage,
                                    self,
                                    cx,
                                )
                                .aria_label("Refresh activity")
                                .tooltip(tooltip_view(
                                    "Refresh the usage statistics shown below.",
                                    p,
                                )),
                            )
                            .child(
                                button(
                                    "usage-clear",
                                    "Clear Statistics",
                                    self.confirmation == "usage",
                                    usage.total > 0,
                                    p,
                                    cx,
                                    |me, _, cx| {
                                        if me.confirmation == "usage" {
                                            me.send(UiCommand::ClearUsage { app: String::new() });
                                            me.confirmation.clear();
                                        } else {
                                            me.confirmation = "usage".to_owned();
                                        }
                                        cx.notify();
                                    },
                                )
                                .tooltip(tooltip_view(
                                    "Permanently delete all locally stored app usage statistics.",
                                    p,
                                ))
                                .child(if self.confirmation == "usage" {
                                    "Confirm Clear"
                                } else {
                                    "Clear Statistics"
                                }),
                            ),
                    ),
            )
            .child(
                row()
                    .pt(px(10.0))
                    .border_t_1()
                    .border_color(p.line)
                    .gap(px(24.0))
                    .items_start()
                    .children(
                        [
                            ("Activations", usage.total.to_string()),
                            ("Tracked Apps", usage.tracked.to_string()),
                            (
                                "Last Used",
                                if usage.last.is_empty() {
                                    "Never".to_owned()
                                } else {
                                    usage.last.clone()
                                },
                            ),
                        ]
                        .into_iter()
                        .map(|(name, data)| {
                            column()
                                .gap(px(2.0))
                                .child(div().font_weight(BOLD).text_size(px(19.0)).child(data))
                                .child(secondary(name, p))
                        }),
                    ),
            )
            .child(heading("Most Used Apps"))
            .when(usage.apps.is_empty(), |element| {
                element.child(secondary("No app activations recorded.", p))
            })
            .child(chart("apps", &usage.apps, true, self, cx))
            .child(heading("Recent Activity"))
            .child(chart("recent", &usage.recent, false, self, cx))
            .into_any_element()
    }
}

#[allow(clippy::too_many_arguments)]
fn app_tile(
    group: &str,
    app: &Application,
    selected: bool,
    tooltip: impl Into<SharedString>,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, usize, &mut Context<Settings>) + 'static,
) -> AnyElement {
    let p = me.palette;
    let enabled = app.rule.editable;
    let act = std::rc::Rc::new(act);
    let mouse_act = act.clone();
    let key_act = act;
    div()
        .id(format!("{group}-{}", app.id))
        .role(Role::Button)
        .aria_label(app.name.clone())
        .aria_selected(selected)
        .w(px(81.0))
        .h(px(88.0))
        .px(px(3.0))
        .pt(px(6.0))
        .gap(px(5.0))
        .relative()
        .flex()
        .flex_col()
        .items_center()
        .justify_start()
        .rounded(px(7.0))
        .border_1()
        .border_color(if selected {
            p.accent
        } else {
            rgb(0).alpha(0.0)
        })
        .bg(if selected { p.select } else { p.surface })
        .when(!enabled, |el| el.opacity(0.5))
        .when(enabled, move |el| {
            el.tab_index(0)
                .cursor_pointer()
                .focus_visible(move |style| style.border_color(p.blue))
                .hover(move |style| {
                    if selected {
                        style.bg(p.accent.alpha(0.30)).border_color(p.blue)
                    } else {
                        style.bg(p.accent.alpha(0.11)).border_color(p.line)
                    }
                })
                .on_mouse_down(
                    MouseButton::Left,
                    cx.listener(move |me, event: &MouseDownEvent, _, cx| {
                        mouse_act(me, event.click_count, cx);
                    }),
                )
                .on_key_down(cx.listener(move |me, event: &gpui::KeyDownEvent, _, cx| {
                    if matches!(event.keystroke.key.as_str(), "enter" | "space") {
                        key_act(me, 1, cx);
                        cx.stop_propagation();
                    }
                }))
        })
        .tooltip(tooltip_view(tooltip, p))
        .when(selected, |element| {
            element.child(
                div()
                    .absolute()
                    .top(px(2.0))
                    .left(px(2.0))
                    .size(px(15.0))
                    .rounded(px(8.0))
                    .bg(p.accent)
                    .text_color(rgb(0xffffff))
                    .text_center()
                    .line_height(px(15.0))
                    .text_size(px(10.0))
                    .child("✓"),
            )
        })
        .child(icon(
            &me.theme,
            &app.icon,
            &app.name,
            39.0,
            if app.running || selected { 1.0 } else { 0.76 },
            p,
        ))
        .child(
            div()
                .w_full()
                .truncate()
                .text_center()
                .text_size(px(10.5))
                .font_weight(MEDIUM)
                .child(app.name.clone()),
        )
        .into_any_element()
}

fn membership<'a>(
    id: &str,
    label: &str,
    apps: impl Iterator<Item = &'a Application>,
    me: &Settings,
    cx: &Context<Settings>,
) -> impl IntoElement {
    let mut apps = apps.peekable();
    column()
        .gap(px(5.0))
        .pt(px(3.0))
        .child(heading(label.to_owned()))
        .when(apps.peek().is_none(), |element| {
            element.child(secondary("No apps assigned.", me.palette))
        })
        .child(
            row()
                .flex_wrap()
                .items_start()
                .gap(px(9.0))
                .children(apps.map(|app| {
                    let app_id = app.id.clone();
                    let tip = format!("{}\n{}\nClick to inspect and edit.", app.name, app.id);
                    app_tile(
                        id,
                        app,
                        me.inspected_app == app.id,
                        tip,
                        me,
                        cx,
                        move |me, _, cx| {
                            me.inspect_app(app_id.clone(), cx);
                        },
                    )
                })),
        )
}

fn chart(
    kind: &'static str,
    counts: &[Count],
    apps: bool,
    me: &Settings,
    cx: &Context<Settings>,
) -> impl IntoElement {
    let p: Palette = me.palette;
    let maximum = counts
        .iter()
        .map(|value| value.count)
        .max()
        .unwrap_or(1)
        .max(1);
    column()
        .gap(px(3.0))
        .max_w(px(760.0))
        .children(counts.iter().take(12).enumerate().map(|(index, entry)| {
            let name = entry.name.clone();
            let fraction = if entry.count == 0 {
                0.0
            } else {
                (entry.count as f32 / maximum as f32).max(0.015)
            };
            let count_tip = format!(
                "{} activation{}",
                entry.count,
                if entry.count == 1 { "" } else { "s" }
            );
            let name_tip = if entry.date.is_empty() {
                entry.name.clone()
            } else {
                format!("{} · {} ({})", entry.name, count_tip, entry.date)
            };
            row()
                .id(format!("chart-{kind}-{index}"))
                .h(px(24.0))
                .px(px(4.0))
                .ml(px(-4.0))
                .rounded(px(4.0))
                .gap(px(9.0))
                .font_weight(MEDIUM)
                .hover(move |style| style.bg(p.raised.alpha(0.55)))
                .child(
                    div()
                        .id(format!("chart-name-{kind}-{index}"))
                        .w(px(168.0))
                        .truncate()
                        .tooltip(tooltip_view(name_tip, p))
                        .child(name),
                )
                .child(
                    div()
                        .id(format!("chart-bar-{kind}-{index}"))
                        .max_w(px(360.0))
                        .flex_1()
                        .min_w_0()
                        .h(px(7.0))
                        .rounded(px(4.0))
                        .bg(p.raised)
                        .tooltip(tooltip_view(count_tip, p))
                        .child(
                            div()
                                .h_full()
                                .rounded(px(4.0))
                                .w(gpui::relative(fraction))
                                .bg(p.accent),
                        ),
                )
                .child(
                    div()
                        .w(px(45.0))
                        .text_right()
                        .child(entry.count.to_string()),
                )
                .child(
                    div()
                        .w(px(60.0))
                        .text_color(p.dim)
                        .child(entry.date.clone()),
                )
                .when(apps, |element| {
                    let id = entry.id.clone();
                    let confirm = format!("usage-{id}");
                    let clear_tip = format!("Clear local usage count for {}.", entry.name);
                    element.child(
                        button(
                            confirm.clone(),
                            format!("Clear usage for {}", entry.name),
                            false,
                            true,
                            p,
                            cx,
                            move |me, _, cx| {
                                if me.confirmation == confirm {
                                    me.send(UiCommand::ClearUsage { app: id.clone() });
                                    me.confirmation.clear();
                                } else {
                                    me.confirmation.clone_from(&confirm);
                                }
                                cx.notify();
                            },
                        )
                        .tooltip(tooltip_view(clear_tip, p))
                        .child(
                            if me.confirmation == format!("usage-{}", entry.id) {
                                "Confirm"
                            } else {
                                "×"
                            },
                        ),
                    )
                })
        }))
}
