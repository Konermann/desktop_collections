# SpaceSets

SpaceSets is a minimal macOS utility for cycling coordinated desktop collections across multiple displays.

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

Use Control+Option+Right and Control+Option+Left to cycle through collections while SpaceSets is running, even when another app is active. The Previous and Next buttons use the same path. To change a shortcut, click its shortcut field and press the replacement key combination.

The collection table shows each collection's desktop numbers at a glance. Edit a collection name directly in the table, drag rows to reorder the cycle, and edit the selected collection's per-display desktop numbers on the right. Reusing a desktop number across displays is allowed for shared/custom layouts.

Before using SpaceSets:

1. Turn on "Displays have separate Spaces" in macOS Desktop & Dock settings.
2. Enable the "Switch to Desktop 1" through "Switch to Desktop 9" keyboard shortcuts in Keyboard Shortcuts > Mission Control.
3. Grant SpaceSets Accessibility permission when macOS prompts, then keep SpaceSets running.

SpaceSets tracks the currently selected collection internally. If you switch Spaces outside SpaceSets, select or apply the matching collection to sync that state again.

The built-in switch method supports Desktops 1 through 9. macOS does not provide a public API for directly assigning Spaces to displays.

## Notes

- SpaceSets stores its presets in `~/Library/Application Support/SpaceSets/settings.json`.
