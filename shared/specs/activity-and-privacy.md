# Activity

- An app is counted each time Desktop Collections brings it to the front or starts it. Other ways to open an app are not counted.
- For each app the count and the time of the last use are kept, plus one total per day for the last 30 days in local time.
- Apps are stored under a SHA-256 fingerprint of their identifier or path. The macOS app also stores the display name, because it lists apps that are no longer installed.
- Only the user can read the file. It is never sent anywhere.
- Counting can be turned off. Single apps and all counts can be deleted.
- If icons follow use, the most used app gets the largest size of the chosen range. An app that was never counted gets the normal size as long as there are no counts at all.
