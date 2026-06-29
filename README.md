# SpaceSets

SpaceSets is a minimal macOS utility for two related workflows:

- Save named monitor-to-desktop presets, such as Desktop 1/2/3 on three displays for one set and Desktop 4/5/6 for another.
- Create Dock-visible app variants with unique bundle identifiers, so macOS can assign each variant to a different Desktop from the Dock menu.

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

## Dock App Variants

Choose an existing `.app`, enter a display name, bundle ID, and optional launch arguments, then create a variant. Variants are written to:

```text
~/Applications/SpaceSets Wrappers
```

Each variant is a copied app bundle with a rewritten `CFBundleIdentifier` and a tiny launcher that execs the original executable inside that copied bundle. This matters because Dock desktop assignment is tied to the app identity that owns the windows; a simple external launcher usually still gives the windows to the original app.

Example arguments:

```text
-no-remote -P Work
--user-data-dir /Users/you/Library/Application Support/Code-Space-A
```

After creating a variant, open it once, keep it in the Dock, and use the Dock item's Options menu to assign it to the desired Desktop.

## Notes

- Copied app variants will not update automatically when the source app updates.
- Some signed or hardened apps may resist being copied, modified, and ad-hoc signed.
- Each unique bundle ID gets its own macOS privacy permissions.
