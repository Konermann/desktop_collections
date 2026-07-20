# Privacy

Desktop Collections operates locally on the Mac. It does not include analytics, advertising, user accounts, or a service that receives your data.

## Information the App Uses

To provide collection switching and app routing, Desktop Collections may inspect:

- connected displays and native macOS Spaces;
- installed application bundles and their icons;
- running application identities and sanitized process markers;
- application windows, window titles, and their Space assignments;
- the apps selected through the Desktop Collections switcher.

Raw process command lines and environment variables are not retained. Incoming web, editor, and application-link payloads are not written to Desktop Collections logs.

## Information Stored Locally

Desktop Collections stores configuration and optional activity statistics under:

```text
~/Library/Application Support/Desktop Collections/
```

The settings file contains collections, shortcuts, application assignments, aliases, and link-routing preferences. Optional activity statistics contain bounded, pseudonymous application fingerprints, display names, local activation counts, and timestamps used for the Activity view and adaptive icon sizing.

Diagnostic logs can contain application names, collection names, desktop identifiers, macOS error messages, and local file paths involved in diagnostics. They remain on the Mac unless you deliberately copy or share them.

## Permissions and System Changes

Desktop Collections asks before enabling its first-run integrations:

- **Accessibility** observes global shortcuts and coordinates native Spaces and windows.
- **Start at Login** registers the app with the macOS Login Items service.
- **VS Code Link Routing** can make Desktop Collections the handler for `vscode://` links.
- **Local Activity Tracking** records app-switcher selections on the Mac.

Web link routing and allowlisted application links are configured separately in Link Routing settings. Apple Events are used to send URLs and new-window requests to applications selected by the user.

## Control and Deletion

Activity tracking can be disabled and its records can be removed from the Activity screen. Diagnostic logs can be viewed or cleared from General settings. A factory reset removes Desktop Collections settings and activity data. The application-support directory can also be deleted after quitting the app.

Removing the app does not automatically change macOS Accessibility, Login Item, Automation, or default URL-handler permissions. Those can be reviewed in System Settings.

## Network Access

Desktop Collections does not contact a Desktop Collections server. Opening a URL can cause the selected browser or application to access the network according to that application's own behavior and privacy policy.
