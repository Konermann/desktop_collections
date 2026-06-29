# SpaceSets

SpaceSets is a minimal macOS menu-bar utility for cycling coordinated desktop collections across multiple displays.

## Build

```sh
./build.sh
open build/SpaceSets.app
```

The build only needs the Apple command line tools. It creates `build/SpaceSets.app`.

## Desktop Collections

SpaceSets defaults to macOS's monitor-owned desktop numbering. With three displays and three desktops per display, the generated collections are:

```text
Collection 1: 1+4+7
Collection 2: 2+5+8
Collection 3: 3+6+9
```

SpaceSets hides in the menu bar by default and automatically registers itself as a Login Item on launch. Use Control+Option+Up to show or hide the SpaceSets window while it is running. Use Control+Option+Right and Control+Option+Left to cycle through collections, even when another app is active. The Previous and Next buttons use the same path. To change a shortcut, click its shortcut field and press the replacement key combination.

Use Command+Option+Tab to open the SpaceSets window switcher. It shows regular apps associated with the current Space collection as a centered horizontal icon strip. SpaceSets learns those collection associations from currently visible windows, then keeps running apps available in the switcher even if they are later hidden or minimized. While the switcher is open, SpaceSets uses a transparent monitor overlay to take focus and consume Tab/arrow input; clicking outside the icon strip or pressing Esc closes the switcher and restores focus to the previously focused app. Hover, Tab/arrow keys, or the mouse wheel move selection; click an icon or press Return to activate it. Recent app usage is remembered while SpaceSets is running and shown first next time. Hide unwanted apps from the switcher with the Hidden Switcher Apps blocklist in the SpaceSets window; the picker is populated from the apps currently available to the switcher. The configured Old Cmd+Tab shortcut is stored for the future native Cmd+Tab replacement, but it is not active yet.

Use Restart SpaceSets from the menu bar item while developing or testing a fresh build.

The collection table shows each collection's desktop numbers at a glance. Edit a collection name directly in the table, drag rows to reorder the cycle, and edit the selected collection's per-display desktop numbers on the right. Reusing a desktop number across displays is allowed for shared/custom layouts.

Before using SpaceSets:

1. Turn on "Displays have separate Spaces" in macOS Desktop & Dock settings.
2. Enable the "Switch to Desktop 1" through "Switch to Desktop 9" keyboard shortcuts in Keyboard Shortcuts > Mission Control.
3. Grant SpaceSets Accessibility permission when macOS prompts.
4. If macOS asks, approve SpaceSets in System Settings > General > Login Items.

SpaceSets tracks the currently selected collection internally. If you switch Spaces outside SpaceSets, select or apply the matching collection to sync that state again.

The built-in switch method supports Desktops 1 through 9. macOS does not provide a public API for directly assigning Spaces to displays.

## Notes

- SpaceSets stores its presets in `~/Library/Application Support/SpaceSets/settings.json`.
