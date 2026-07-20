# User Documentation

## Desktop Collections

A collection groups one native macOS desktop from each connected display. With three displays and three desktops per display, the default layout is:

```text
Collection 1: D1 + D4 + D7
Collection 2: D2 + D5 + D8
Collection 3: D3 + D6 + D9
```

Use the Collections screen to rename and reorder collections, name displays and desktops, edit assignments, reset generated desktop IDs, or equalize native Spaces after changing the monitor layout. Automatic native Space management is enabled by default, but it relies on Mission Control UI automation and can be disabled.

The app tracks the selected collection internally. **Restore Desktops** reapplies its assignments if manual Space changes leave the visible desktops out of sync.

## Default Shortcuts

All shortcuts can be changed or disabled from Shortcuts.

| Shortcut | Action |
| --- | --- |
| Control+Option+Left | Previous collection |
| Control+Option+Right | Next collection |
| Control+Option+Up | Show or hide settings |
| Control+Option+Down | Restore the selected collection |
| Control+Option+1 through 9 | Select Collections 1 through 9 |
| Control+Option+0 | Select Collection 10 |
| Option+Tab | Open the collection app switcher |

Desktop Collections sends the configured Mission Control shortcuts rapidly enough to change coordinated displays together. macOS does not provide a public API for assigning native Spaces to displays.

Before collection switching can work, enable the matching numbered shortcuts in **System Settings > Keyboard > Keyboard Shortcuts > Mission Control**. Enable every **Switch to Desktop** entry used by your collections. Desktops 1 through 10 use Control+1 through Control+0; Desktops 11 through 20 use Control+Option+1 through Control+Option+0. General settings includes a button that opens the Keyboard pane.

Closing the Desktop Collections settings window does not quit the app. It continues running from the menu bar and leaves the Dock and Command+Tab list until a settings or onboarding window is opened again.

## App Switcher

Option+Tab opens apps grouped by collection. The active collection is centered; neighboring collections appear above and below. Quick Access is independent membership, so an app may appear both there and in normal collection rows.

Controls:

- Tab, Left, Right, or the mouse wheel moves within the selected row.
- Up and Down selects another collection.
- Command enters the separate Quick Access row; Option returns to the collection row.
- Number keys 1 through 9 and 0 select positions 1 through 10 without activating them.
- Command+number selects that position in Quick Access.
- Typing letters filters collection and Quick Access apps.
- Return or clicking an icon activates the selected app.
- Escape or clicking outside the switcher cancels and restores the previously focused app.

Mouse hover selects only after recent pointer movement, so a resting pointer does not interfere with keyboard navigation. Apps can be hidden from the switcher without deleting their other configuration.

### App Membership and Identity

Unknown apps belong to Collection 1. An app can be assigned to several collections, and Quick Access does not imply assignment to every normal collection. Alternative display names can distinguish otherwise similar app variants.

Exact application paths and live process identities keep normal apps and Parall-created variants separate. **Window per Collection** marks apps such as Finder, browsers, and editors that should reuse one process but maintain a separate window in each collection. If the current collection has no suitable window, Desktop Collections asks the app to create one there.

Apps found on an unexpected desktop remain selectable and show their current and suggested desktop placement. Global search can include all collections; selecting a result uses the same tested collection-and-app transition as normal switcher navigation.

## Link Routing

The Links screen groups Web Links, VS Code Links, Application Links, and Security.

### Web Links

Enable **Route Web Links by Collection** to make Desktop Collections the HTTP and HTTPS handler. macOS may ask for confirmation. Disabling routing restores the remembered browser.

The default browser family sets the preferred family across collections. Automatic routing prefers an assigned app from that family, then another assigned browser when that fallback is enabled, and finally the remembered system browser. A collection-specific browser override always wins.

Running app variants receive URLs directly through their exact process. Stopped variants launch from their stored application path. Chrome-style web apps are excluded from browser candidates.

### VS Code Links

VS Code routing is enabled by default. Automatic selection supports Visual Studio Code, VSCodium, Cursor, and exact Parall variants. Each collection may also choose an exact editor override.

Sanitized routing accepts standard file, settings, and Remote SSH forms:

```text
vscode://file/project/File.swift:10:2
vscode://settings/editor.wordWrap
vscode://vscode-remote/ssh-remote+server/srv/projects/sample
```

For compatible forks, Desktop Collections preserves the payload and changes only the outer scheme to the scheme declared by the selected editor.

### Application Links

Application Links expose only apps explicitly added to the allowlist. Copy a base link from the app's row:

```text
desktop-collections://open/<route-uuid>
desktop-collections://open/<route-uuid>?collection=<collection-uuid>
desktop-collections://open/<route-uuid>?url=<percent-encoded-absolute-url>
```

Omitting `collection` uses the active collection. Omitting `url` only opens or focuses the app.

Incoming link sanitization is enabled by default. Safe mode limits size and encoding, rejects unknown routes and parameters, prevents recursive Desktop Collections links, and requires payload schemes declared by the target app. Disabling sanitization allows broader valid URL payloads, but never shell commands, arbitrary executable paths, environment variables, or raw process arguments.

## Activity and Privacy

Activity records local app-selection counts for optional usage-based icon sizing and small statistics views. Raw app paths and identifiers are fingerprinted before being stored. Tracking can be disabled, individual apps can be removed, and all activity can be cleared.

Configuration is stored in:

```text
~/Library/Application Support/Desktop Collections/settings.json
```

Usage statistics are stored beside it. Settings includes controls to reveal the configuration file, reset preferences while keeping collections, or perform a factory reset.

## Spaces Diagnostics

Advanced Spaces diagnostics expose a Hammerspoon-style view of displays, Spaces, windows, watchers, and selected private macOS operations. The UI marks unavailable or known-broken commands. Outputs are copyable and window IDs are annotated with human-readable app/window details where available.

These diagnostics depend on undocumented macOS behavior and can change after system updates. Core collection switching does not require every diagnostic command to work.

## Known Limitations

Desktop Collections cannot currently move windows between native macOS Spaces. Recent macOS releases changed the private window-movement interfaces used by this class of utility. The app therefore treats placement as informational: it identifies windows on an unexpected desktop and shows the desktop and monitor that would be the appropriate target.

The remaining Spaces diagnostic functions also rely on undocumented macOS interfaces. Their availability is detected at runtime, but an operating-system update can still change their results or disable them.

## Troubleshooting

- If shortcuts do nothing, recheck Accessibility permission and the matching Mission Control desktop shortcuts.
- If visible desktops no longer match the selected collection, use Restore Desktops.
- After adding or rearranging displays, use Equalize Spaces in Collections and verify the generated assignments.
- If Accessibility permission resets after development builds, use a stable local signing identity as described in [Installation](installation.md).
- Restart Desktop Collections from its menu-bar menu after replacing a development build.
