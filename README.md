# SpaceSets

SpaceSets is a minimal macOS utility for saving named monitor-to-desktop presets, such as Desktop 1/2/3 on three displays for one set and Desktop 4/5/6 for another.

## Build

```sh
./build.sh
open build/SpaceSets.app
```

The build only needs the Apple command line tools. It creates `build/SpaceSets.app`.

## Desktop Presets

SpaceSets applies a preset by moving the pointer to each display and posting the standard Control+number desktop shortcut for that display. This keeps the app small and avoids private Mission Control APIs.

Before using Apply:

1. Turn on "Displays have separate Spaces" in macOS Desktop & Dock settings.
2. Enable the "Switch to Desktop 1" through "Switch to Desktop 9" keyboard shortcuts in Keyboard Shortcuts > Mission Control.
3. Grant SpaceSets Accessibility permission when macOS prompts.

The built-in apply method supports Desktops 1 through 9. macOS does not provide a public API for directly assigning Spaces to displays.

## Notes

- SpaceSets stores its presets in `~/Library/Application Support/SpaceSets/settings.json`.
