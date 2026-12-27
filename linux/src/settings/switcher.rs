//! The page Switcher: how the switcher looks and what it does. Every option is a question with pictures
//! as answers, and the small switcher above the page shows what the one under the pointer does.
use super::Settings;
use super::questions::Question;
use super::slider::{Sizes, even_digits};
use super::widgets::{column, note, plate, row, section};
use crate::icons::own_icon;
use crate::platform::QuickMode;
use gpui::{Context, Div, Window, div, prelude::*, px};

/// The largest icon in the example.
const LARGEST_ICON: f32 = 170.0;

/// Two columns.
fn halves(parts: impl IntoIterator<Item = Div>) -> Div {
    let parts = parts.into_iter().map(Styled::min_w_0);
    div()
        .grid()
        .grid_cols(2)
        .gap_x(px(24.0))
        .gap_y(px(18.0))
        .children(parts)
}

impl Settings {
    pub fn switcher_page(&mut self, window: &Window, cx: &mut Context<Self>) -> Div {
        let p = self.palette;
        let about = "Apps that you need in every collection.";
        let quick = section("Quick Access", about, p).child(self.quick_modes(cx));
        let mut questions = vec![
            Question::SearchesAllCollections,
            Question::StaysOnDesktop,
            Question::OpensMissingWindow,
            Question::ShowsEachWindow,
        ];
        // The other ways have nothing to connect.
        if self.data.options.quick_mode == QuickMode::Separate {
            questions.push(Question::ConnectsSameApp);
        }
        let questions = questions.into_iter();
        let behavior: Vec<_> = questions
            .map(|question| self.question(question, cx))
            .collect();
        let options = self.data.options.clone();
        let sizes = [
            (Question::FitsIcons, Sizes::Fit, options.fit_range),
            (
                Question::EnlargesOftenUsedApps,
                Sizes::Usage,
                options.usage_range,
            ),
        ];
        let sizes = sizes.map(|(question, sizes, range)| {
            let is_on = question.is_on(&options);
            self.question(question, cx)
                .child(self.size_slider(sizes, range, is_on, cx))
        });
        column()
            .child(quick)
            .child(section("Behavior", "", p).child(halves(behavior)))
            .child(
                section("Icons", "", p)
                    .child(halves(sizes))
                    .child(self.icon_sizes(window, cx)),
            )
    }

    /// Icons that are exactly as large as in the switcher.
    fn icon_sizes(&self, window: &Window, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let sizes = self.preview.read(cx).icon_sizes(window, cx);
        let about = match &sizes.place {
            Some(place) => format!("As large as in the switcher for {place}."),
            None => "As large as in the switcher.".to_owned(),
        };
        let shown = if sizes.rare == sizes.often {
            vec![("All apps", sizes.usual)]
        } else {
            vec![
                ("Rarely used", sizes.rare),
                ("Sometimes used", sizes.usual),
                ("Often used", sizes.often),
            ]
        };
        let icons = shown.into_iter().map(|(name, size)| {
            let drawn = size.min(LARGEST_ICON);
            let smaller = if drawn < size { " (shown smaller)" } else { "" };
            column()
                .flex_1()
                .min_w_0()
                .items_center()
                .gap(px(6.0))
                .child(own_icon(drawn))
                .child(
                    note(format!("{name}, {size:.0} px{smaller}"), p)
                        .text_center()
                        .font_features(even_digits()),
                )
        });
        plate(p)
            .gap(px(10.0))
            .child(note(about, p))
            .child(row().items_end().children(icons))
    }
}
