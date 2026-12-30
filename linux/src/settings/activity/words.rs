//! Says in words what the page Activity shows.
use super::summary::{Days, Filter, Span};
use crate::activity::date_of;

/// A piece of a sentence, and whether it is the important part.
pub type Part = (String, bool);

/// For example "You opened Firefox 12 times in Study in the last 7 days."
pub fn sentence(
    count: u32,
    app: Option<&str>,
    collection: Option<&str>,
    filter: &Filter,
) -> Vec<Part> {
    let usual = |text: &str| (text.to_owned(), false);
    let strong = |text: &str| (text.to_owned(), true);
    let mut parts = vec![
        usual("You opened "),
        app.map_or_else(|| usual("apps"), strong),
        usual(" "),
        strong(&times(count)),
    ];
    if let Some(collection) = collection {
        parts.extend([usual(" in "), strong(collection)]);
    }
    let when = match (filter.days, filter.span) {
        (Some(days), _) => format!(" {}", on_days(days)),
        (None, Span::Week) => " in the last 7 days".to_owned(),
        (None, Span::Month) => " in the last 30 days".to_owned(),
        (None, Span::All) => " so far".to_owned(),
    };
    let time = time(filter.weekday, filter.hour).map_or(String::new(), |time| format!(", {time}"));
    parts.push(usual(&format!("{when}{time}.")));
    parts
}

pub fn times(count: u32) -> String {
    if count == 1 {
        "once".to_owned()
    } else {
        format!("{} times", number(count))
    }
}

/// With a comma for thousands.
pub fn number(count: u32) -> String {
    let digits = count.to_string();
    let mut text = String::new();
    for (index, digit) in digits.chars().enumerate() {
        if index > 0 && (digits.len() - index).is_multiple_of(3) {
            text.push(',');
        }
        text.push(digit);
    }
    text
}

pub fn per_day(count: u32, days: i64) -> String {
    let average = f64::from(count) / days.max(1) as f64;
    if average < 0.75 {
        "Less than once a day".to_owned()
    } else {
        format!("About {} a day", times(average.round() as u32))
    }
}

/// "on Tuesday, 22 December", "from 7 Dec to 13 Dec" or "in December 2026".
fn on_days(days: Days) -> String {
    let before = match days.count() {
        1 => "on",
        2..=7 => "from",
        _ => "in",
    };
    format!("{before} {}", name_of(days))
}

fn format(day: i64, format: &str) -> String {
    date_of(day).strftime(format).to_string()
}

/// "Tuesday, 22 December", "7 Dec to 13 Dec" or "December 2026".
pub fn name_of(days: Days) -> String {
    match days.count() {
        1 => format(days.first, "%A, %-d %B"),
        2..=7 => format!(
            "{} to {}",
            format(days.first, "%-d %b"),
            format(days.last, "%-d %b")
        ),
        _ => format(days.first, "%B %Y"),
    }
}

/// "22 December".
pub fn short_date(day: i64) -> String {
    format(day, "%-d %B")
}

/// Below a column of the chart.
pub fn short_name(days: Days, among: usize) -> String {
    match days.count() {
        1 if among <= 14 => format(days.first, "%a"),
        ..=7 => format(days.first, "%-d %b"),
        _ => format(days.first, "%b"),
    }
}

/// "on Tuesdays from 10 to 11", or only one of the two.
pub fn time(weekday: Option<usize>, hour: Option<usize>) -> Option<String> {
    let weekday = weekday.map(|weekday| format!("on {}s", weekday_name(weekday)));
    let hour = hour.map(|hour| format!("from {}", hours(hour)));
    let parts: Vec<String> = weekday.into_iter().chain(hour).collect();
    (!parts.is_empty()).then(|| parts.join(" "))
}

/// Monday is 0.
pub fn weekday_name(weekday: usize) -> &'static str {
    const NAMES: [&str; 7] = [
        "Monday",
        "Tuesday",
        "Wednesday",
        "Thursday",
        "Friday",
        "Saturday",
        "Sunday",
    ];
    NAMES[weekday % 7]
}

/// "10 to 11".
pub fn hours(hour: usize) -> String {
    format!("{hour} to {}", hour + 1)
}

/// With a large first letter.
pub fn capital(text: &str) -> String {
    let mut letters = text.chars();
    let first = letters.next().map(|letter| letter.to_uppercase());
    first.into_iter().flatten().chain(letters).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_sentence_says_what_is_shown() {
        // A Tuesday.
        let day = 20_809;
        let say = |count, app, collection, filter: Filter| -> String {
            let parts = sentence(count, app, collection, &filter);
            parts.into_iter().map(|(text, _)| text).collect()
        };
        assert_eq!(
            say(1_234, None, None, Filter::default()),
            "You opened apps 1,234 times in the last 7 days."
        );
        let filter = Filter {
            span: Span::Month,
            weekday: Some(1),
            hour: Some(10),
            ..Filter::default()
        };
        assert_eq!(
            say(1, Some("Firefox"), Some("Study"), filter),
            "You opened Firefox once in Study in the last 30 days, on Tuesdays from 10 to 11."
        );
        let filter = |first, last| Filter {
            days: Some(Days { first, last }),
            ..Filter::default()
        };
        assert_eq!(
            say(3, None, None, filter(day, day)),
            "You opened apps 3 times on Tuesday, 22 December."
        );
        assert_eq!(
            say(3, None, None, filter(day - 1, day + 5)),
            "You opened apps 3 times from 21 Dec to 27 Dec."
        );
        assert_eq!(
            say(3, None, None, filter(day - 21, day + 9)),
            "You opened apps 3 times in December 2026."
        );
        let all = Filter {
            span: Span::All,
            ..Filter::default()
        };
        assert_eq!(say(0, None, None, all), "You opened apps 0 times so far.");
    }

    #[test]
    fn numbers_are_easy_to_read() {
        assert_eq!(
            ["7", "812", "1,000", "1,234,567"],
            [7, 812, 1_000, 1_234_567].map(number)
        );
        assert_eq!(per_day(149, 100), "About once a day");
        assert_eq!(per_day(10, 100), "Less than once a day");
        assert_eq!(per_day(490, 10), "About 49 times a day");
        let day = |first| Days { first, last: first };
        assert_eq!(short_name(day(20_809), 7), "Tue");
        assert_eq!(short_name(day(20_809), 30), "22 Dec");
        assert_eq!(capital("on Mondays"), "On Mondays");
        assert_eq!(hours(23), "23 to 24");
    }
}
