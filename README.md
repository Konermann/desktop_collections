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

Use Command+Option+Tab to open the SpaceSets window switcher. It shows apps grouped by desktop collection: the active collection is centered, the previous collection is dimmed above it, and the next collection is dimmed below it. SpaceSets learns app-level collection assignments from currently visible windows and from apps selected in the switcher, then keeps running apps available even if they are later hidden or minimized. Use Up/Down to change the selected collection row, Tab/Left/Right or the mouse wheel to move within that row, click an icon or press Return to activate it, and press Esc to close. Highlighting an app previews it behind the selector while keeping the selector order stable; aborting restores focus to the previously focused app. Hide unwanted apps from the switcher with the Hidden Switcher Apps blocklist in the SpaceSets window. The configured Old Cmd+Tab shortcut is stored for the future native Cmd+Tab replacement, but it is not active yet.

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
