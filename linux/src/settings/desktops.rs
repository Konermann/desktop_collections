//! The page Desktops: which desktops belong to which collection.
use super::Settings;
use super::bubbles::Color;
use super::dialog::Question;
use super::widgets::{
    Help, Kind, button, column, command, flow, group, note, option, place_chip, section,
    section_with, setting,
};
use crate::platform::{Preferences, UiCommand};
use gpui::{Context, Div, Role, SharedString, Toggled, Window, prelude::*};

/// What is different from one desktop for each collection. Nothing if there is one for each already.
fn mismatch(data: &Preferences) -> Option<String> {
    let shared = match data.sharing_collections {
        0 => None,
        1 => Some("One collection shares a desktop"),
        _ => Some("Some collections share desktops"),
    };
    let extra = match data.extra_desktops {
        0 => None,
        1 => Some("one desktop belongs to none".to_owned()),
        count => Some(format!("{count} desktops belong to none")),
    };
    match (shared, extra) {
        (Some(shared), Some(extra)) => Some(format!("{shared}, and {extra}")),
        (Some(shared), None) => Some(shared.to_owned()),
        (None, Some(extra)) => {
            let (first, rest) = extra.split_at(1);
            Some(format!("{}{rest}", first.to_uppercase()))
        }
        (None, None) => None,
    }
}

impl Settings {
    pub fn desktops_page(&mut self, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let p = self.palette;
        let mut collections = self.data.collections.iter();
        let shown = collections.find(|entry| entry.id == self.desktops_of);
        let Some(shown) = shown.cloned() else {
            return column().child(note("Waiting for KWin and the list of apps.", p));
        };
        let id = shown.id.clone();
        let switch = button(
            "collection-apply",
            format!("Switch to {}", shown.name),
            Kind::Usual,
            self.data.ready,
            if self.data.independent {
                format!("Shows the desktops of {} on all displays.", shown.name)
            } else {
                format!("Shows the desktop of {}.", shown.name)
            },
            self,
            cx,
            move |me, _, _| me.send(UiCommand::CollectionApply { id: id.clone() }),
        );
        let chips = self.data.collections.iter().map(|entry| {
            let on = entry.id == shown.id;
            let id = entry.id.clone();
            place_chip(
                SharedString::from(format!("desktops-of-{}", entry.id)),
                entry.name.clone(),
                Color::of_collection(entry.color),
                on,
                self,
                cx,
                move |me, _, _| me.desktops_of.clone_from(&id),
            )
            .role(Role::RadioButton)
            .aria_toggled(Toggled::from(on))
        });
        let chips = flow(7.0)
            .id("desktops-of")
            .role(Role::RadioGroup)
            .aria_label("Desktops of")
            .children(chips);
        let desktops = section_with("Desktops of", "", switch, p)
            .child(chips)
            .children(self.displays(&shown, window, cx));
        column().child(desktops).child(self.automatic_desktops(cx))
    }

    fn automatic_desktops(&self, cx: &Context<Self>) -> Div {
        // Nobody has decided anything as long as the app has not asked.
        let on = self.data.options.auto_manage_desktops == Some(true);
        let automatic = option(
            "autoManageDesktops",
            "Add and remove desktops together with collections",
            on,
            "A new collection gets a desktop of its own, and a removed one takes it along. Other \
             desktops stay as they are.",
            self,
            cx,
        );
        let mismatch = mismatch(&self.data).filter(|_| self.data.ready);
        let mismatch = mismatch.map(|text| {
            let matching = button(
                "match-desktops",
                "Match Desktops...",
                Kind::Usual,
                true,
                "Every collection then has exactly one desktop.",
                self,
                cx,
                |me, window, cx| me.match_desktops(window, cx),
            );
            setting(text, matching).into_any_element()
        });
        let kde = command(
            "kde-desktops",
            "Open KDE Virtual Desktops",
            true,
            Help::None,
            UiCommand::OpenKcm {
                panel: "kcm_kwin_virtualdesktops".to_owned(),
            },
            self,
            cx,
        );
        let rows = std::iter::once(automatic.into_any_element())
            .chain(mismatch)
            .chain([setting("Number and names of all desktops", kde).into_any_element()]);
        let about = "Each collection has a desktop of its own.";
        let p = self.palette;
        section("Automatic", about, p).child(group(rows, p))
    }

    /// Makes as many desktops as there are collections. Asks before any go.
    fn match_desktops(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let (title, loss, remove) = match self.data.extra_desktops {
            0 => return self.send(UiCommand::CollectionEqualize),
            1 => (
                "Remove one desktop?".to_owned(),
                "A desktop that no collection uses. The windows on it move to another one."
                    .to_owned(),
                "Remove Desktop",
            ),
            count => (
                format!("Remove {count} desktops?"),
                format!(
                    "{count} desktops that no collection uses. The windows on them move to other \
                     ones."
                ),
                "Remove Desktops",
            ),
        };
        let question = Question::new(title)
            .loses([loss])
            .keeps(["Your collections, their desktops and all windows"])
            .answer(remove, |me, _, _| me.send(UiCommand::CollectionEqualize))
            .or_cancel();
        self.ask(question, window, cx);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_page_says_what_does_not_match() {
        let text = |sharing_collections: usize, extra_desktops: usize| {
            mismatch(&Preferences {
                sharing_collections,
                extra_desktops,
                ..Preferences::default()
            })
        };
        assert_eq!(text(0, 0), None);
        assert_eq!(
            text(1, 0).as_deref(),
            Some("One collection shares a desktop")
        );
        assert_eq!(text(0, 1).as_deref(), Some("One desktop belongs to none"));
        assert_eq!(text(0, 3).as_deref(), Some("3 desktops belong to none"));
        assert_eq!(
            text(2, 1).as_deref(),
            Some("Some collections share desktops, and one desktop belongs to none")
        );
    }
}
