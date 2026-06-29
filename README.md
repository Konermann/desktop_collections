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

Choose an existing `.app`, enter a variant name, bundle ID, and optional launch arguments, then create a variant. Variants are written to:

```text
~/Applications/SpaceSets Wrappers
```

Each variant is a tiny wrapper app with its own `CFBundleIdentifier`. It opens the original app bundle with LaunchServices instead of copying or modifying the app. This keeps Firefox, VS Code, and other apps on their normal profiles, settings, caches, signatures, and update path.

The wrapper identity is useful for Dock placement and Dock desktop assignment. The launched windows still belong to the original app, so leave the original app's Dock assignment set to "None" when you want the wrapper's assigned desktop to decide where new windows appear.

Example arguments:

```text
-no-remote -P Work
--user-data-dir /Users/you/Library/Application Support/Code-Space-A
```

Enable "Open as new instance" when the app needs a fresh process for those arguments. Firefox profile-specific variants often need it; ordinary "open this app from this Dock desktop" variants usually do not.

After creating a variant, open it once, keep it in the Dock, and use the wrapper Dock item's Options menu to assign it to the desired Desktop.

## Notes

- Variants made by older SpaceSets builds were full app copies. Delete those and recreate them to get lightweight shared-config wrappers.
- If the original app itself is assigned to a Desktop in the Dock, macOS may prefer that assignment over the wrapper's launch desktop.
- Each wrapper has its own Dock identity, but app permissions and settings remain with the original app because the original app is what actually launches.
