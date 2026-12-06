use super::{Settings, widgets::*};
use crate::platform::{Application, Count};
use crate::style::{BOLD, MEDIUM, Palette, icon};
use gpui::{AnyElement, Context, Role, div, prelude::*, px, rgb};
use serde_json::json;

impl Settings {
    pub fn collections(&self, width: f32, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let collection = self
            .data
            .collections
            .iter()
            .find(|entry| entry.id == self.collection);
        let id = self.collection.clone();
        let index = self
            .data
            .collections
            .iter()
            .position(|entry| entry.id == id)
            .unwrap_or(0);
        let summary = |entry: &crate::platform::Collection| {
            let name = |id: &str| {
                self.data
                    .desktops
                    .iter()
                    .find(|desk| desk.id == id)
                    .map_or("Unavailable", |desk| desk.name.as_str())
            };
            if !self.data.independent || entry.assignments.is_empty() {
                name(&entry.desktop).to_owned()
            } else {
                self.data
                    .outputs
                    .iter()
                    .map(|output| {
                        let desktop = entry
                            .assignments
                            .get(&output.id)
                            .map_or(entry.desktop.as_str(), String::as_str);
                        name(desktop)
                    })
                    .collect::<Vec<_>>()
                    .join(" + ")
            }
        };
        let left = column()
            .flex_1()
            .min_w_0()
            .gap(px(10.0))
            .child(
                row()
                    .gap(px(6.0))
                    .child(
                        command(
                            "collection-new",
                            "＋",
                            self.data.ready,
                            json!({"cmd":"collection_add"}),
                            self,
                            cx,
                        )
                        .aria_label("Add collection"),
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
                                    me.send(json!({"cmd":"collection_remove","id":me.collection}));
                                    me.confirmation.clear();
                                } else {
                                    me.confirmation = "collection".to_owned();
                                }
                                cx.notify();
                            },
                        )
                        .child(if self.confirmation == "collection" {
                            "Confirm removal"
                        } else {
                            "−"
                        }),
                    )
                    .child(
                        command(
                            "collection-up",
                            "↑",
                            collection.is_some() && index > 0,
                            json!({"cmd":"collection_reorder","id":id,"offset":-1}),
                            self,
                            cx,
                        )
                        .aria_label("Move collection up"),
                    )
                    .child(
                        command(
                            "collection-down",
                            "↓",
                            collection.is_some() && index + 1 < self.data.collections.len(),
                            json!({"cmd":"collection_reorder","id":id,"offset":1}),
                            self,
                            cx,
                        )
                        .aria_label("Move collection down"),
                    )
                    .child(
                        command(
                            "collection-restore",
                            "⟳",
                            self.data.ready,
                            json!({"cmd":"collection_restore"}),
                            self,
                            cx,
                        )
                        .aria_label("Restore active collection"),
                    )
                    .child(
                        command(
                            "collection-kcm",
                            "▦",
                            true,
                            json!({"cmd":"open_kcm","panel":"kcm_kwin_virtualdesktops"}),
                            self,
                            cx,
                        )
                        .aria_label("Open KDE Virtual Desktops"),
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
                    .children(self.data.collections.iter().map(|entry| {
                        let chosen = entry.id == self.collection;
                        let active = entry.id == self.data.active;
                        let entry_id = entry.id.clone();
                        button(
                            format!("collection-{}", entry.id),
                            entry.name.clone(),
                            false,
                            true,
                            p,
                            cx,
                            move |me, _, cx| {
                                me.collection.clone_from(&entry_id);
                                me.open_menu.clear();
                                me.confirmation.clear();
                                cx.notify();
                            },
                        )
                        .role(Role::ListBoxOption)
                        .aria_selected(chosen)
                        .w_full()
                        .h(px(31.0))
                        .rounded(px(0.0))
                        .px(px(8.0))
                        .gap(px(8.0))
                        .justify_start()
                        .bg(if chosen { p.hover } else { p.well })
                        .child(
                            div()
                                .w(gpui::relative(0.52))
                                .truncate()
                                .font_weight(BOLD)
                                .child(format!(
                                    "{}{}",
                                    if active { "●  " } else { "" },
                                    entry.name
                                )),
                        )
                        .child(div().min_w_0().truncate().child(summary(entry)))
                    })),
            );
        let editor = collection.map(|entry| {
            let id = entry.id.clone();
            let name_id = id.clone();
            let desktop_id = id.clone();
            let outputs = std::iter::once(choice("", "Follow the active window"))
                .chain(self.data.outputs.iter().map(|output| choice(output.id.clone(), output.name.clone()))).collect();
            let default = if self.data.independent { "Default desktop" } else { "Shared desktop" };
            column().flex_1().min_w_0().gap(px(10.0))
                .child(heading(format!("Desktop Assignment: {}", entry.name)))
                .child(row().child(div().w(px(108.0)).child("Collection name"))
                    .child(input(format!("name-{id}"), &entry.name, "Collection name", "Collection name", false, self, cx,
                        move |me, name, _| me.send(json!({"cmd":"collection_edit","id":name_id,"field":"name","value":name})))))
                .child(row().items_start().child(div().w(px(108.0)).pt(px(3.0)).child(default))
                    .child(chooser(format!("base-desktop-{id}"), default, &entry.desktop, self.data.desktops.clone(), true, self, cx,
                        move |me, desktop, _| me.send(json!({"cmd":"collection_edit","id":desktop_id,"field":"desktop","value":desktop})))))
                .children(self.data.outputs.iter().enumerate().map(|(index, output)| {
                    let collection_id = id.clone();
                    let output_id = output.id.clone();
                    let assigned = entry.assignments.get(&output.id).map_or("", String::as_str);
                    let choices = std::iter::once(choice("", "Use default desktop")).chain(self.data.desktops.iter().cloned()).collect();
                    row().items_start().child(div().w(px(108.0)).flex_shrink_0().flex().flex_col()
                        .child(row().gap(px(5.0)).child(div().rounded(px(7.0)).bg(p.accent).text_color(rgb(0xffffff))
                            .w(px(17.0)).text_center().text_size(px(9.0)).font_weight(BOLD).child((index + 1).to_string()))
                            .child(div().truncate().font_weight(BOLD).child(output.name.clone())))
                        .child(secondary(if output.scale > 0.0 { format!("{}×", output.scale) } else { "Scale unavailable".into() }, p)))
                        .child(if self.data.independent {
                            chooser(format!("output-{}-{id}", output.id), format!("Desktop for {}", output.name), assigned, choices, true, self, cx,
                                move |me, desktop, _| me.send(json!({"cmd":"collection_output","id":collection_id,"output":output_id,"desktop":desktop})))
                        } else {
                            secondary(format!("{} · shared desktop", output.desktop), p).into_any_element()
                        })
                }))
                .child(row().items_start().child(div().w(px(108.0)).pt(px(3.0)).child("Switcher output"))
                    .child(chooser(format!("collection-display-{id}"), "Switcher output", &entry.output, outputs, true, self, cx,
                        move |me, value, _| me.send(json!({"cmd":"collection_edit","id":id,"field":"output","value":value})))))
                .child(row().pt(px(4.0)).gap(px(7.0))
                    .child(command("collection-prev", "‹", self.data.ready, json!({"cmd":"collection_step","offset":-1}), self, cx)
                        .aria_label("Previous collection"))
                    .child(command("collection-apply", "▶  Apply Collection", self.data.ready,
                        json!({"cmd":"collection_apply","id":entry.id}), self, cx))
                    .child(command("collection-next", "›", self.data.ready, json!({"cmd":"collection_step","offset":1}), self, cx)
                        .aria_label("Next collection")))
                .when(self.data.out_of_sync, |element| element.child(secondary("The current desktops differ from the active collection.", p)))
                .into_any_element()
        });
        row()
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
            })
            .into_any_element()
    }

    pub fn apps(&self, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let query = self.app_filter.to_lowercase();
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
        let targets = [
            ("@quick", "Every Collection (Quick Access)"),
            ("@search", "Search Only"),
        ]
        .into_iter()
        .chain(
            self.data
                .collections
                .iter()
                .map(|entry| (entry.id.as_str(), entry.name.as_str())),
        );
        let chosen_targets: Vec<_> = self
            .targets
            .iter()
            .filter(|entry| !entry.starts_with('@'))
            .cloned()
            .collect();
        let editable = self
            .data
            .apps
            .iter()
            .find(|app| app.id == self.inspected_app);
        let mut assignments = section(p)
            .child(heading("Switcher App Collections"))
            .child(secondary("Choose apps and assign them to Quick Access, Search Only, or one or more collections.", p))
            .child(row().flex_wrap().gap(px(6.0))
                .child(button("apps-highlight-all", "Toggle All", false, !apps.is_empty(), p, cx, {
                    let ids: Vec<_> = apps.iter().map(|app| app.id.clone()).collect();
                    move |me, _, cx| {
                        if ids.iter().all(|id| me.highlights.contains(id)) {
                            for id in &ids { me.highlights.remove(id); }
                        } else {
                            me.highlights.extend(ids.iter().cloned());
                        }
                        cx.notify();
                    }
                }).child("Toggle All"))
                .child(command("apps-add-selected", "Add Highlighted", !self.highlights.is_empty() && !self.targets.is_empty(),
                    json!({"cmd":"app_assign_many","apps":self.highlights,"collections":chosen_targets,
                           "quick":self.targets.contains("@quick"),"searchOnly":self.targets.contains("@search")}), self, cx))
                .child(button("apps-clear", "Clear Highlights", false, !self.highlights.is_empty(), p, cx,
                    |me, _, cx| { me.highlights.clear(); cx.notify(); }).child("Clear Highlights"))
                .child(command("apps-refresh", "Refresh Apps", true, json!({"cmd":"refresh_apps"}), self, cx))
                .child(button("apps-inspect", "Edit App", false, self.highlights.len() == 1, p, cx, |me, _, cx| {
                    if let Some(id) = me.highlights.first() {
                        me.inspect_app(id.clone(), cx);
                    }
                }).child("Edit App"))
                .child(button("apps-catalog", "Include Installed Apps", self.installed_apps, true, p, cx, |me, _, cx| {
                    me.installed_apps = !me.installed_apps;
                    cx.notify();
                }).child(if self.installed_apps { "Installed and running" } else { "Running apps" }))
                .child(div().w(px(182.0)).child(input("app-filter", &self.app_filter, "Find apps", "Filter apps", true, self, cx,
                    |me, text, cx| { me.app_filter = text.to_owned(); cx.notify(); }))))
            .child(row().gap(px(7.0)).flex_wrap().children(targets.map(|(id, name)| {
                let on = self.targets.contains(id);
                let key = id.to_owned();
                button(format!("target-{id}"), name.to_string(), on, true, p, cx, move |me, _, cx| {
                    if !me.targets.remove(&key) { me.targets.insert(key.clone()); }
                    cx.notify();
                }).aria_selected(on).child(name.to_string())
            })))
            .child(row().flex_wrap().items_start().gap(px(9.0)).children(apps.iter().map(|app| {
                let id = app.id.clone();
                app_tile("candidate", app, self.highlights.contains(&id), self, cx, move |me, cx| {
                    if !me.highlights.remove(&id) { me.highlights.insert(id.clone()); }
                    cx.notify();
                })
            })))
            .when(apps.is_empty(), |element| element.child(secondary("No apps match this view.", p)))
            .when(apps.len() == 48, |element| element.child(secondary("Filter by name or desktop entry to find more apps.", p)))
            .child(membership("quick", "Every Collection (Quick Access)", self.data.apps.iter().filter(|app| app.rule.quick), self, cx))
            .child(membership("search", "Search Only", self.data.apps.iter().filter(|app| app.rule.search_only), self, cx));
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
            section(p)
                .child(heading(name))
                .child(secondary(text, p))
                .child(
                    row().flex_wrap().items_start().gap(px(9.0)).children(
                        self.data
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
                                app_tile(key, app, checked, self, cx, move |me, _| {
                                    me.send(
                                    json!({"cmd":"app_edit","id":id,"field":key,"value":!checked}),
                                );
                                })
                            }),
                    ),
                )
        };
        column().gap(px(12.0))
            .when_some(editable, |element, app| element.child(self.app_details(app, cx)))
            .child(assignments)
            .child(window_policy("perCollection", "Window per Collection",
                "Open or select a separate app window for each collection.", |app| app.rule.per_collection))
            .child(window_policy("allDesktops", "All Desktops",
                "Treat open windows as local in every collection. Use Ctrl+P in the switcher to pin an actual KWin window.", |app| app.rule.all_desktops))
            .child(section(p).child(membership("configured", "Configured Apps", self.data.apps.iter().filter(|app| app.configured && !app.rule.blocked), self, cx)))
            .child(section(p).child(membership("hidden", "Hidden Switcher Apps", self.data.apps.iter().filter(|app| app.rule.blocked), self, cx)))
            .into_any_element()
    }

    fn inspect_app(&mut self, id: String, cx: &mut Context<Self>) {
        self.inspected_app = id;
        self.scroll.set_offset(gpui::point(px(0.0), px(0.0)));
        cx.notify();
    }

    fn app_details(&self, app: &Application, cx: &Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let id = app.id.clone();
        let alias_id = id.clone();
        let match_id = id.clone();
        let action_id = id.clone();
        section(p)
            .child(row().justify_between()
                .child(row().child(icon(&self.theme, &app.icon, &app.name, 32.0, 1.0, p))
                    .child(column().gap(px(2.0)).child(heading(app.name.clone())).child(secondary(app.id.clone(), p))))
                .child(button("app-inspector-done", "Done", false, true, p, cx,
                    |me, _, cx| { me.inspected_app.clear(); cx.notify(); }).child("Done")))
            .child(row().child(div().w(px(135.0)).child("Display name")).child(input(format!("alias-{id}"),
                &app.rule.name, "Display name", "Use desktop entry name", false, self, cx,
                move |me, value, _| me.send(json!({"cmd":"app_edit","id":alias_id,"field":"name","value":value})))))
            .when(app.launchable, |element| element.child(row().child(div().w(px(135.0)).child("Window identity match"))
                .child(input(format!("match-{id}"), &app.rule.identity_match, "Window identity match", "Match an app ID or XWayland class", false, self, cx,
                    move |me, value, _| me.send(json!({"cmd":"app_edit","id":match_id,"field":"match","value":value}))))))
            .when(app.launchable, |element| element.child(row().items_start().child(div().w(px(135.0)).child("New-window action"))
                .child(chooser(format!("action-{id}"), "New-window action", &app.rule.new_window_action,
                    app.rule.actions.clone(), true, self, cx,
                    move |me, value, _| me.send(json!({"cmd":"app_edit","id":action_id,"field":"newWindowAction","value":value}))))))
            .child(row().flex_wrap().children([
                ("quick","Quick Access",app.rule.quick), ("searchOnly","Search Only",app.rule.search_only),
                ("blocked","Hide from Switcher",app.rule.blocked), ("perCollection","Window per Collection",app.rule.per_collection),
                ("allDesktops","All Desktops",app.rule.all_desktops),
            ].into_iter().map(|(field, name, on)| {
                toggle(format!("app-{field}"), name, on, true,
                    json!({"cmd":"app_edit","id":id,"field":field,"value":!on}), self, cx)
            })))
            .child(row().flex_wrap().children(self.data.collections.iter().map(|collection| {
                let on = app.rule.collections.contains(&collection.id);
                toggle(format!("app-collection-{}",collection.id), collection.name.clone(), on, true,
                    json!({"cmd":"app_assign","app":id,"collection":collection.id,"on":!on}), self, cx)
            })))
    }

    pub fn activity(&self, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let usage = &self.data.usage;
        column()
            .gap(px(11.0))
            .child(
                row()
                    .justify_between()
                    .child(option_toggle(
                        "track",
                        "Record App Usage Locally",
                        self.data.options.track,
                        self,
                        cx,
                    ))
                    .child(
                        row()
                            .child(
                                command(
                                    "usage-refresh",
                                    "⟳",
                                    true,
                                    json!({"cmd":"usage_refresh"}),
                                    self,
                                    cx,
                                )
                                .aria_label("Refresh activity"),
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
                                            me.send(json!({"cmd":"usage_clear"}));
                                            me.confirmation.clear();
                                        } else {
                                            me.confirmation = "usage".to_owned();
                                        }
                                        cx.notify();
                                    },
                                )
                                .child(
                                    if self.confirmation == "usage" {
                                        "Confirm Clear"
                                    } else {
                                        "Clear Statistics"
                                    },
                                ),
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
                                    "—".to_owned()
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
            .child(chart(&usage.apps, true, self, cx))
            .child(heading("Recent Activity"))
            .child(chart(&usage.recent, false, self, cx))
            .into_any_element()
    }
}

fn app_tile(
    group: &str,
    app: &Application,
    selected: bool,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, &mut Context<Settings>) + 'static,
) -> AnyElement {
    let p = me.palette;
    button(
        format!("{group}-{}", app.id),
        app.name.clone(),
        false,
        app.rule.editable,
        p,
        cx,
        move |me, _, cx| act(me, cx),
    )
    .aria_selected(selected)
    .w(px(81.0))
    .h(px(88.0))
    .px(px(3.0))
    .pt(px(6.0))
    .gap(px(5.0))
    .relative()
    .flex_col()
    .justify_start()
    .rounded(px(7.0))
    .border_color(if selected { p.blue } else { rgb(0).alpha(0.0) })
    .bg(if selected { p.select } else { p.surface })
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
                    app_tile(
                        id,
                        app,
                        me.inspected_app == app.id,
                        me,
                        cx,
                        move |me, cx| {
                            me.inspect_app(app_id.clone(), cx);
                        },
                    )
                })),
        )
}

fn chart(counts: &[Count], apps: bool, me: &Settings, cx: &Context<Settings>) -> impl IntoElement {
    let p: Palette = me.palette;
    let maximum = counts
        .iter()
        .map(|value| value.count)
        .max()
        .unwrap_or(1)
        .max(1);
    column()
        .gap(px(5.0))
        .max_w(px(760.0))
        .children(counts.iter().take(12).map(|entry| {
            let name = entry.name.clone();
            let fraction = entry.count as f32 / maximum as f32;
            row()
                .h(px(22.0))
                .gap(px(9.0))
                .font_weight(MEDIUM)
                .child(div().w(px(168.0)).truncate().child(name))
                .child(
                    div()
                        .max_w(px(360.0))
                        .flex_1()
                        .min_w_0()
                        .h(px(7.0))
                        .rounded(px(4.0))
                        .bg(p.raised)
                        .child(
                            div()
                                .h_full()
                                .rounded(px(4.0))
                                .w(gpui::relative(fraction))
                                .bg(p.quiet),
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
                                    me.send(json!({"cmd":"usage_clear","app":id}));
                                    me.confirmation.clear();
                                } else {
                                    me.confirmation.clone_from(&confirm);
                                }
                                cx.notify();
                            },
                        )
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
