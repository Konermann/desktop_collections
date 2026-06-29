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

Each variant is a linked app bundle with its own `CFBundleIdentifier`. It keeps a tiny launcher and variant-specific `Info.plist`, while the original app's executable payload, resources, and frameworks are symlinked instead of copied. This gives macOS a distinct Dock app identity without duplicating a 500 MB app bundle.

Because the original app's resources are still used, apps such as Firefox and VS Code should keep their normal profiles, settings, caches, and update path. The generated app has its own Dock identity, so each variant can be kept in the Dock and assigned to a different Desktop.

Example arguments:

```text
-no-remote -P Work
--user-data-dir /Users/you/Library/Application Support/Code-Space-A
```

After creating a variant, open it once, keep it in the Dock, and use the variant Dock item's Options menu to assign it to the desired Desktop.

## Notes

- Variants made by older SpaceSets builds were either full app copies or simple open-forwarding wrappers. Delete those and recreate them to get linked app bundles with separate Dock identities.
- If an app derives its settings strictly from `CFBundleIdentifier`, a unique Dock identity can still imply separate settings. Firefox and VS Code generally keep their main profile/config data outside the bundle identifier.
- Source app updates should usually flow through because heavy bundle contents are symlinked, but recreate variants if the source app changes its executable name or bundle layout.
