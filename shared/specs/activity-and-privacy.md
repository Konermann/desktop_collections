# Activity

- An app is counted each time Desktop Collections brings it to the front or starts it. Other ways to open an app are not counted.
- Two things are kept, and both can be turned off together:
  - **Counts:** one for each app, and a total for each of the last 30 days. They decide how large icons are.
  - **Journal:** a line for each opened app with the hour, the app and its collection, and with the app and the collection before. Lines go after a year. There are no minutes, no names and no window titles in it.
- Hours and days are those of the clock of the user, so ten o'clock stays ten o'clock after a journey.
- Hidden apps are never written down as the app before.
- Apps and collections are stored under a SHA-256 fingerprint of their identifier or path, and the journal only has its first 12 digits. The macOS app also stores the name of each app with its count, because it lists apps that are no longer installed. The Linux app adds them up as *Removed apps*. With more than 256 apps, the macOS app drops those that were not used for the longest time, so it also stores the day of the last use.
- Only the user can read the files. They are never sent anywhere.
- Single apps and everything can be deleted, from the counts and from the journal. A single app also leaves the total and the days, as far as the journal knows when it was opened.
- If icons follow use, the most used app gets the largest size of the chosen range. An app that was never counted gets the normal size as long as there are no counts at all.

## The page

- From top to bottom: the filters, a sentence that says what the page shows, days, hours of the week, apps, and a ring with the ways from app to app. Filters and sentence stay in place while the charts scroll.
- A click on a day, an hour, a weekday or an app is a filter for all other charts. Several filters add up. A chart ignores the filter that was chosen in itself, so that the choice still has its neighbors to compare with.
- Colors stand for collections and are those of the bubbles. Everything without a known collection is gray.
- Counts from before the journal are part of the totals, and the page says since when it knows more.
- Up to 31 days are shown as days, up to half a year as weeks and more as months.

The [test cases](../fixtures/activity-cases.json) say what a line of the journal looks like and what each chart counts.
